import AVFoundation
import Foundation

/// A fresh snapshot of evidence only. The caller must recheck the device,
/// ring, read head and authorization before acting on it.
struct BackedUpPrefix {
    let end: UInt64
    let missing: RingRead?
    let missingUntil: UInt64
    // Local coverage alone can guide a read, never a release.
    let prefetch: Range<UInt64>?
    let awaitingBackup: Bool
    let waitingFor: String?
    let folder: URL?

    func matchesFolder(_ store: RecordingStore) throws -> Bool {
        guard let folder else { return false }
        return try store.withFolder(create: false) { $0.standardizedFileURL == folder }
    }

    private struct Session {
        let id: UUID
        let range: Range<UInt64>
        let chunks: [URL]
    }

    // A rendered session is complete. Its endpoints can rule it out of a
    // future scan, but cannot establish that any record is safe to release.
    final class Catalog: @unchecked Sendable {
        private struct Endpoints {
            let device: UUID
            let ring: UInt64
            let start: UInt64?
            let end: UInt64?
        }

        private let lock = NSLock()
        private var sessions: [URL: Endpoints] = [:]

        fileprivate func excludes(_ path: URL, device: UUID, info: RingInfo, window: Range<UInt64>) -> Bool {
            lock.withLock {
                guard let session = sessions[path] else { return false }
                guard session.device == device, session.ring == info.ring, let start = session.start,
                      start < window.upperBound else { return true }
                return session.end.map { $0 <= window.lowerBound } ?? false
            }
        }

        fileprivate func remember(_ path: URL, head: Receipt, end: UInt64?) {
            lock.withLock {
                sessions[path] = Endpoints(device: head.device, ring: head.ring, start: head.start, end: end)
            }
        }
    }

    static func plan(spool: Spool, store: RecordingStore, device: UUID, info: RingInfo,
                     through: UInt64? = nil,
                     catalog: Catalog? = nil,
                     uploaded: ((URL) throws -> Bool)? = nil) throws -> BackedUpPrefix {
        // The sequential cursor limits the scan. It never proves custody.
        let ceiling = min(info.write, through ?? info.write)
        guard ceiling > info.read else {
            return BackedUpPrefix(end: info.read, missing: nil, missingUntil: info.read,
                                  prefetch: nil, awaitingBackup: false, waitingFor: nil, folder: nil)
        }
        let limit = info.read + min(ceiling - info.read, RingRead.window * 12)
        let window = info.read..<limit
        let sessions = try candidates(spool, device: device, info: info, window: window, catalog: catalog)
        let result = try store.withFolder(create: false) { folder in
            var verified: [UInt64: Data] = [:]
            var end = info.read
            var gapEnd = limit
            var pending = false
            var waitingFor: String?
            // Report the file type only. Never log paths or recording names.
            let confirm: (URL) throws -> Bool = { url in
                let ready = try uploaded?(url) ?? confirmedUpload(url)
                if !ready { waitingFor = "iCloud confirmation for \(url.lastPathComponent)" }
                return ready
            }
            for session in sessions {
                try Task.checkCancellation()
                if session.range.lowerBound > end {
                    gapEnd = session.range.lowerBound
                    break
                }
                let backed = try check(session, spool: spool, store: store, folder: folder,
                                       device: device, info: info, window: window,
                                       uploaded: confirm, verified: &verified)
                if !backed {
                    // An incomplete duplicate cannot establish a longer prefix.
                    end = max(info.read, min(end, session.range.lowerBound))
                    pending = true
                    break
                }
                end = max(end, min(limit, session.range.upperBound))
            }
            let missing = pending || end == limit ? nil :
                try RingRead(start: end, end: end + min(RingRead.window, gapEnd - end))
            return BackedUpPrefix(end: end, missing: missing, missingUntil: missing == nil ? end : gapEnd,
                                  prefetch: firstGap(in: window, sessions: sessions),
                                  awaitingBackup: pending,
                                  waitingFor: pending ? (waitingFor ?? "the oldest clip to be saved and copied") : nil,
                                  folder: folder.standardizedFileURL)
        }
        try Task.checkCancellation()
        guard try result.matchesFolder(store) else { throw StoreError.conflict }
        return result
    }

    // The ordered sessions include pending uploads. Merge their coverage even
    // when the proof above stopped at an incomplete or overlapping backup.
    private static func firstGap(in window: Range<UInt64>, sessions: [Session]) -> Range<UInt64>? {
        var next = window.lowerBound
        for session in sessions {
            if session.range.lowerBound > next { return next..<session.range.lowerBound }
            next = max(next, session.range.upperBound)
            if next >= window.upperBound { return nil }
        }
        return next..<window.upperBound
    }

    // Read only the endpoints of unrelated sessions. Reopen the complete
    // receipt chain only for sessions touching the current prefix.
    private static func candidates(_ spool: Spool, device: UUID, info: RingInfo,
                                   window: Range<UInt64>, catalog: Catalog?) throws -> [Session] {
        var result: [Session] = []
        for id in try spool.sessions() {
            try Task.checkCancellation()
            let path = spool.raw(id)
            if catalog?.excludes(path, device: device, info: info, window: window) == true { continue }
            let completed = catalog != nil && spool.store.files.fileExists(atPath: spool.wav(id).path)
            let chunks = try spool.chunks(id)
            guard let first = chunks.first, let last = chunks.last else { continue }
            let head = try spool.index(first)
            guard head.device == device, head.ring == info.ring, let start = head.start,
                  start < window.upperBound else {
                if completed { catalog?.remember(path, head: head, end: nil) }
                continue
            }
            let tail = first == last ? head : try spool.index(last)
            guard tail.device == device, tail.ring == info.ring, let end = tail.end,
                  start < end, end <= info.write else { throw RingError.changed }
            // Commit scan progress per session so cancellation can resume on the next pass.
            if completed { catalog?.remember(path, head: head, end: end) }
            if end > window.lowerBound {
                result.append(Session(id: id, range: start..<end, chunks: chunks))
            }
        }
        return result.sorted { $0.range.lowerBound < $1.range.lowerBound }
    }

    private static func check(_ session: Session, spool: Spool, store: RecordingStore, folder: URL,
                              device: UUID, info: RingInfo, window: Range<UInt64>,
                              uploaded: (URL) throws -> Bool, verified: inout [UInt64: Data]) throws -> Bool {
        let local = store.directory(session.id)
        let stamp = local.appendingPathComponent(".export-date")
        // relativePath would create a stamp on first publication. A planner
        // must never mutate an unpublished recording or invent a backup path.
        guard try available(stamp) else { return false }
        let clip = try store.readRecording(session.id)
        guard clip.source == "Omi pendant" else { throw StoreError.conflict }
        let cloud = folder.appendingPathComponent(try store.relativePath(clip))
        let localRaw = local.appendingPathComponent("raw")
        let cloudRaw = cloud.appendingPathComponent("raw")
        for directory in [spool.raw(session.id), local, localRaw, folder, cloud.deletingLastPathComponent(),
                          cloud, cloudRaw] {
            guard try available(directory, directory: true) else { return false }
        }
        let original = local.appendingPathComponent("original.wav")
        guard try available(spool.wav(session.id)),
              store.files.contentsEqual(atPath: spool.wav(session.id).path, andPath: original.path)
        else { throw StoreError.conflict }
        for name in ["metadata.json", "original.wav", "audio.wav"] {
            guard try matches(local.appendingPathComponent(name), cloud.appendingPathComponent(name),
                              uploaded: uploaded) else { return false }
        }

        // Manual history can be longer than one pass. Check the entire chain
        // and sample count, but only reopen packet payloads inside this window.
        // The smallest packet has one length byte and two payload bytes.
        let maxFrames = (RingInfo.bytes - 4) / 3
        var next = session.range.lowerBound
        var frames = 0
        for (index, chunk) in session.chunks.enumerated() {
            try Task.checkCancellation()
            let name = String(format: "%020llu", UInt64(index))
            let receipt = try spool.index(chunk)
            guard chunk.lastPathComponent == name, receipt.device == device, receipt.ring == info.ring,
                  receipt.start == next, let end = receipt.end, end > next, end <= session.range.upperBound,
                  end - next <= RingRead.window, receipt.dropped <= info.dropped,
                  receipt.bytes == Int(end - next) * RingInfo.bytes,
                  receipt.frameCounts.count == Int(end - next), receipt.timestamps.count == Int(end - next),
                  receipt.frameCounts.allSatisfy({ (1...maxFrames).contains($0) }) else { throw RingError.changed }
            frames += receipt.frameCounts.reduce(0, +)
            let range = next..<end
            next = end
            guard range.overlaps(window) else { continue }
            let imported = localRaw.appendingPathComponent(name)
            let backup = cloudRaw.appendingPathComponent(name)
            for directory in [chunk, imported, backup] {
                guard try available(directory, directory: true) else { return false }
            }
            for filename in ["index.json", "packets.bin"] {
                let source = chunk.appendingPathComponent(filename)
                let copy = imported.appendingPathComponent(filename)
                guard try available(source), try available(copy),
                      store.files.contentsEqual(atPath: source.path, andPath: copy.path)
                else { throw StoreError.conflict }
                guard try matches(copy, backup.appendingPathComponent(filename), uploaded: uploaded)
                else { return false }
            }
            let payload = chunk.appendingPathComponent("packets.bin")
            guard try payload.resourceValues(forKeys: [.fileSizeKey]).fileSize == receipt.bytes
            else { throw RingError.incomplete }
            let (actual, bytes) = try spool.verified(chunk)
            guard actual == receipt else { throw RingError.changed }
            try RingRecords(bytes).validateDecoding()
            for sequence in range.clamped(to: window) {
                let offset = Int(sequence - range.lowerBound) * RingInfo.bytes
                let record = bytes.subdata(in: offset..<(offset + RingInfo.bytes))
                if let saved = verified[sequence], saved != record { throw StoreError.conflict }
                verified[sequence] = record
            }
        }
        guard next == session.range.upperBound, clip.duration == Double(frames) / 50 else {
            throw StoreError.invalidAudio
        }
        for url in [original, store.wav(clip)] {
            let audio = try AVAudioFile(forReading: url)
            defer { audio.close() }
            guard audio.length == Int64(frames) * 320, audio.fileFormat.sampleRate == 16_000,
                  audio.fileFormat.channelCount == 1, audio.fileFormat.commonFormat == .pcmFormatInt16
            else { throw StoreError.invalidAudio }
        }
        return true
    }

    private static func available(_ url: URL, directory: Bool = false) throws -> Bool {
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let values = try url.resourceValues(forKeys: [.isSymbolicLinkKey, .isRegularFileKey, .isDirectoryKey])
        guard values.isSymbolicLink == false, (directory ? values.isDirectory : values.isRegularFile) == true
        else { throw StoreError.conflict }
        return true
    }

    private static func matches(_ local: URL, _ cloud: URL, uploaded: (URL) throws -> Bool) throws -> Bool {
        guard try available(local) else { throw StoreError.invalidAudio }
        guard try available(cloud), try uploaded(cloud) else { return false }
        guard FileManager.default.contentsEqual(atPath: local.path, andPath: cloud.path)
        else { throw StoreError.conflict }
        return try uploaded(cloud)
    }

    private static func confirmedUpload(_ url: URL) throws -> Bool {
        // Requery the provider, including after reading bytes. A local file,
        // cached status, or an offloaded placeholder cannot prove custody.
        var fresh = url
        fresh.removeAllCachedResourceValues()
        let values = try fresh.resourceValues(forKeys: [
            .isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemIsUploadingKey,
            .ubiquitousItemUploadingErrorKey, .ubiquitousItemDownloadingErrorKey,
            .ubiquitousItemDownloadingStatusKey, .ubiquitousItemHasUnresolvedConflictsKey
        ])
        if let error = values.ubiquitousItemUploadingError ?? values.ubiquitousItemDownloadingError {
            throw error
        }
        if values.ubiquitousItemHasUnresolvedConflicts == true { throw StoreError.conflict }
        return values.isUbiquitousItem == true && values.ubiquitousItemIsUploaded == true &&
            values.ubiquitousItemIsUploading != true && values.ubiquitousItemHasUnresolvedConflicts == false &&
            values.ubiquitousItemDownloadingStatus == .current
    }
}
