import CryptoKit
import Foundation

enum Timeline {
    private struct Stream: Hashable {
        let device: UUID
        let ring: UInt64
    }

    private struct Record {
        let recordingID: UUID
        let start: Double
        let end: Double
        let position: RingPosition
        var stamp: Date?
        let payload: SHA256.Digest
        var duration: Double { end - start }
    }

    private final class Snapshot {
        let records: [Record]
        init(_ records: [Record]) { self.records = records }
    }

    // A library snapshot is immutable. Cache only verified timing and identity,
    // never Opus bytes or the selected transcript, which can change on retry.
    private static let cache: NSCache<NSString, Snapshot> = {
        let cache = NSCache<NSString, Snapshot>()
        cache.totalCostLimit = 8 * 1024 * 1024
        return cache
    }()

    static func captureDate(_ seconds: UInt32, imported: Date) -> Date? {
        guard seconds >= 1_700_000_000, seconds < 0x80000000 else { return nil }
        let date = Date(timeIntervalSince1970: Double(seconds))
        return date <= imported.addingTimeInterval(1) ? date : nil
    }

    private static func records(_ clip: Recording, spool: Spool) throws -> [Record] {
        let raw = spool.store.directory(clip.id).appendingPathComponent("raw")
        guard clip.source == "Omi pendant" else { return [] }
        let chunks = try spool.store.children(raw).sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !chunks.isEmpty else { throw StoreError.invalidAudio }
        var signature = "\(raw.path)|\(clip.duration)|\(clip.created.timeIntervalSinceReferenceDate)"
        for chunk in chunks {
            for file in ["index.json", "packets.bin"] {
                let attrs = try spool.store.files.attributesOfItem(atPath: chunk.appendingPathComponent(file).path)
                guard let inode = attrs[.systemFileNumber], let size = attrs[.size],
                      let modified = attrs[.modificationDate] as? Date else { throw StoreError.invalidAudio }
                signature += "|\(inode)|\(size)|\(modified.timeIntervalSinceReferenceDate)"
            }
        }
        let key = signature as NSString
        if let saved = cache.object(forKey: key) { return saved.records }

        var records = [Record]()
        var frames = 0
        var prior: Receipt?
        for chunk in chunks {
            let (receipt, bytes) = try spool.verified(chunk)
            guard let start = receipt.start else { return [] }
            if let prior {
                guard prior.device == receipt.device, prior.ring == receipt.ring,
                      prior.end == start else { throw RingError.changed }
            }
            prior = receipt
            for i in receipt.frameCounts.indices {
                let stamp = captureDate(receipt.timestamps[i], imported: clip.created)
                let offset = i * RingInfo.bytes
                // Firmware can date an initially undated record on a later
                // read. Compare the packed payload after the UTC prefix.
                let digest = SHA256.hash(data: bytes[(offset + 4)..<(offset + RingInfo.bytes)])
                let position = RingPosition(device: receipt.device, ring: receipt.ring,
                                            next: start + UInt64(i) + 1, dropped: receipt.dropped)
                let begin = Double(frames) / 50
                frames += receipt.frameCounts[i]
                records.append(Record(recordingID: clip.id, start: begin, end: Double(frames) / 50,
                                      position: position, stamp: stamp, payload: digest))
            }
        }
        guard records.isEmpty || Double(frames) / 50 == clip.duration else { throw StoreError.invalidAudio }
        cache.setObject(Snapshot(records), forKey: key, cost: records.count * MemoryLayout<Record>.stride)
        return records
    }

    static func load(_ items: [Conversation], store: RecordingStore,
                     checkpoints: Set<RingPosition> = []) throws -> [TimelineSpan] {
        let spool = Spool(store: store)
        var streams = [Stream: [Record]]()
        var runs = [UUID: UUID]()
        var unordered = [TimelineSpan]()
        let ordered = items.sorted {
            if $0.clip.created != $1.clip.created { return $0.clip.created < $1.clip.created }
            return $0.id.uuidString < $1.id.uuidString
        }
        for item in ordered {
            guard !item.isComment, !item.isPhoneMonologue else { continue }
            runs[item.id] = item.run?.id
            let records: [Record]
            var issue: String?
            do {
                records = try Self.records(item.clip, spool: spool)
            } catch {
                // A damaged receipt must not block unrelated clips or authorize
                // deduplication, an elapsed pause or a mute at an unknown head.
                records = []
                issue = "Audio timing could not be verified. Review this clip in Recordings."
            }
            guard let first = records.first else {
                // File imports and live BLE arrivals supply no capture clock.
                let source = SourceRange(recordingID: item.id, runID: item.run?.id,
                                         start: 0, end: item.clip.duration)
                unordered.append(TimelineSpan(source: source, date: nil, position: nil,
                                              continuity: .uncertain, issue: issue))
                continue
            }
            let stream = Stream(device: first.position.device, ring: first.position.ring)
            streams[stream, default: []].append(contentsOf: records)
        }

        // Merge by capture time while keeping each ring's sequence authoritative.
        // Undated runs inherit a neighboring sort key only, never a public date.
        var result = [(Date, TimelineSpan)]()
        for (_, records) in streams.sorted(by: {
            if $0.key.device != $1.key.device { return $0.key.device.uuidString < $1.key.device.uuidString }
            return $0.key.ring < $1.key.ring
        }) {
            let spans = build(records, runs: runs, checkpoints: checkpoints)
            var time = spans.compactMap(\.date).first ?? .distantFuture
            for span in spans {
                if let date = span.date { time = max(time, date) }
                result.append((time, span))
            }
        }
        var timeline = [TimelineSpan]()
        for (_, span) in result.sorted(by: { $0.0 < $1.0 }) {
            if let prior = timeline.last, span.continuity == .contiguous || span.continuity == .pause,
               prior.position?.device != span.position?.device || prior.position?.ring != span.position?.ring {
                timeline.append(TimelineSpan(source: span.source, date: span.date,
                                             position: span.position, continuity: .uncertain))
            } else {
                timeline.append(span)
            }
        }
        return timeline + unordered
    }

    private static func unique(_ records: [Record]) -> [Record] {
        var result = [Record]()
        var payloads = [SHA256.Digest: Int]()
        for record in records.sorted(by: { $0.position.next < $1.position.next }) {
            if result.last?.position.next != record.position.next { payloads.removeAll() }
            if let index = payloads[record.payload] {
                // Preserve the first imported audio, even if the clock was
                // subsequently confirmed by a second read of that record.
                if result[index].stamp == nil { result[index].stamp = record.stamp }
                continue
            }
            payloads[record.payload] = result.count
            result.append(record)
        }
        return result
    }

    private static func build(_ records: [Record], runs: [UUID: UUID],
                              checkpoints: Set<RingPosition>) -> [TimelineSpan] {
        var spans = [TimelineSpan]()
        var prior: Record?
        var date: Date?
        var latestStamp: Date?
        let records = unique(records)
        var ambiguousHead: UInt64?
        for (index, value) in records.enumerated() {
            var record = value
            var continuity = classify(record, after: prior)
            let next = record.position.next
            if index + 1 < records.count && records[index + 1].position.next == next {
                ambiguousHead = next
            }
            if let ambiguousHead, next == ambiguousHead || prior?.position.next == ambiguousHead {
                // Neither side of conflicting payloads can establish a pause
                // or supply shared speech for a matching speaker.
                if continuity == .contiguous || continuity == .pause { continuity = .uncertain }
            }
            // Do not bridge a clock reset or attach an impossible date to a
            // long run of audio that exceeds the clock's elapsed seconds.
            if let stamp = record.stamp {
                let expected = date.flatMap { start in prior.map { start.addingTimeInterval($0.duration) } }
                if latestStamp.map({ stamp < $0 }) == true ||
                    expected.map({ stamp.timeIntervalSince($0) < record.duration - 1 }) == true {
                    record.stamp = nil
                    if continuity == .contiguous || continuity == .pause { continuity = .uncertain }
                } else {
                    latestStamp = stamp
                }
            }
            if continuity == .contiguous, record.stamp != nil, let prior, let previous = date {
                date = previous.addingTimeInterval(prior.duration)
            } else {
                date = record.stamp?.addingTimeInterval(-record.duration)
            }
            defer { prior = record }
            guard record.start < record.end else { continue }

            if let last = spans.last, last.source.recordingID == record.recordingID,
               last.source.end == record.start,
               let endpoint = last.position, !checkpoints.contains(endpoint),
               continuity == .contiguous, (last.date == nil) == (date == nil) {
                let source = SourceRange(recordingID: record.recordingID, runID: runs[record.recordingID],
                                         start: last.source.start, end: record.end)
                spans.removeLast()
                spans.append(TimelineSpan(source: source, date: last.date, position: record.position,
                                          continuity: last.continuity, gapRecords: last.gapRecords))
            } else {
                let gapRecords: Range<UInt64>?
                if continuity == .gap, let prior, prior.position.next < next - 1 {
                    gapRecords = prior.position.next..<(next - 1)
                } else {
                    gapRecords = nil
                }
                let source = SourceRange(recordingID: record.recordingID, runID: runs[record.recordingID],
                                         start: record.start, end: record.end)
                spans.append(TimelineSpan(source: source, date: date, position: record.position,
                                          continuity: continuity, gapRecords: gapRecords))
            }
        }
        return spans
    }

    private static func classify(_ record: Record, after prior: Record?) -> Continuity {
        guard let prior else { return record.stamp == nil ? .uncertain : .start }
        if record.position.next == prior.position.next { return .overlap }
        if record.position.next - prior.position.next > 1 ||
            record.position.dropped > prior.position.dropped { return .gap }
        guard record.position.dropped == prior.position.dropped else { return .uncertain }
        guard let before = prior.stamp, let after = record.stamp else { return .contiguous }
        // sd_card.c stamps writes in whole seconds. transport.c can flush a
        // partial pack after one idle second. Allow both before inferring a pause.
        return after.timeIntervalSince(before) > record.duration + 2 ? .pause : .contiguous
    }
}
