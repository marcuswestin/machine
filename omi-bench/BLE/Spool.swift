import Foundation
import CryptoKit

extension RecordingStore {
    // A committed import already holds the original WAV and packet directory.
    // Retry missing or mismatched copies through normal recovery and validation.
    func needsPendantRecovery(_ id: UUID, spool: Spool) -> Bool {
        guard let clip = try? readRecording(id), clip.source == "Omi pendant" else { return true }
        let local = directory(id)
        return !files.contentsEqual(atPath: spool.raw(id).path, andPath: local.appendingPathComponent("raw").path)
            || !files.contentsEqual(atPath: spool.wav(id).path, andPath: local.appendingPathComponent("original.wav").path)
    }
}

struct LivePacket: Codable {
    let received: Date
    let bytes: Data
}

struct LiveLog: Codable {
    var packets: [LivePacket] = []
    var marks: [Data] = []
    var gaps = 0
}

struct Receipt: Codable, Equatable {
    let device: UUID
    let ring, dropped: UInt64
    let start, end: UInt64?
    let timestamps: [UInt32]
    let frameCounts: [Int]
    let bytes: Int
    let sha256: Data
}

/// One recording directory can contain many separately committed transfer windows.
/// A window becomes eligible for reclaim only after its bytes and index are fsynced.
struct Spool {
    let store: RecordingStore
    var root: URL { store.root }

    // Verify raw snapshots in the library without changing directory protection.
    init(store: RecordingStore) {
        self.store = store
    }

    init(_ root: URL) throws {
        store = try RecordingStore(root: root)
        #if os(iOS)
        try FileManager.default.setAttributes(
            [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication], ofItemAtPath: root.path)
        #endif
    }

    func raw(_ id: UUID) -> URL { store.directory(id) }
    func wav(_ id: UUID) -> URL { root.appendingPathComponent("\(id).wav") }
    func chunks(_ id: UUID) throws -> [URL] {
        try store.children(raw(id)).sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    func sessions() throws -> [UUID] {
        try store.children(root).compactMap { UUID(uuidString: $0.lastPathComponent) }
    }

    func save(_ bytes: Data, device: UUID, info: RingInfo, start: UInt64?, session: UUID) throws -> URL {
        let parent = raw(session)
        try store.files.createDirectory(at: parent, withIntermediateDirectories: true)
        let stage = try store.stagingDirectory(in: parent)
        let payload = stage.appendingPathComponent("packets.bin")
        try bytes.write(to: payload)
        let index = try receipt(bytes, device: device, ring: info.ring, dropped: info.dropped, start: start)
        if let end = index.end, end > info.write { throw RingError.changed }
        try JSONEncoder().encode(index).write(to: stage.appendingPathComponent("index.json"))
        let name = String(format: "%020llu", UInt64(try chunks(session).count))
        let destination = parent.appendingPathComponent(name, isDirectory: true)
        try store.commit(stage, as: destination)
        try store.flushDirectory(root)
        return destination
    }

    // Commit only a complete reply after fresh INFO confirms the range. Keep
    // each receipt independently replayable by existing installations.
    func saveBatch(_ data: Data, cursor: inout AutomaticCursor, info: RingInfo, range: RingRead,
                   session: UUID, latest: Bool) throws {
        guard data.count == Int(range.end - range.start) * RingInfo.bytes else { throw RingError.changed }
        try cursor.beginBatch(in: self, info: info, range: range, session: session, latest: latest)
        try saveWindows(data, device: cursor.device, info: info, range: range, session: session) { url, part in
            try cursor.confirm(url, spool: self, info: info, range: part, latest: latest)
        }
        try cursor.finishBatch(in: self)
    }

    // Older gaps share the same durable receipts, but must leave the live cursor alone.
    func saveHistory(_ data: Data, device: UUID, info: RingInfo, range: RingRead, session: UUID) throws {
        // Reject an incomplete reply before any part of it can mask a gap.
        let records = try RingRecords(data)
        guard records.counts.allSatisfy({ $0 > 0 }) else { throw RingError.incomplete }
        try records.validateDecoding()
        try saveWindows(data, device: device, info: info, range: range, session: session) { url, part in
            let (receipt, _) = try verified(url)
            guard receipt.start == part.start, receipt.end == part.end else { throw RingError.changed }
        }
    }

    private func saveWindows(_ data: Data, device: UUID, info: RingInfo, range: RingRead, session: UUID,
                             confirm: (URL, RingRead) throws -> Void) throws {
        guard range.end <= info.write, range.start >= info.read,
              data.count == Int(range.end - range.start) * RingInfo.bytes else { throw RingError.changed }
        var start = range.start
        while start < range.end {
            let end = start + min(RingRead.window, range.end - start)
            let part = try RingRead(start: start, end: end)
            let lower = Int(start - range.start) * RingInfo.bytes
            let upper = Int(end - range.start) * RingInfo.bytes
            let url = try save(data.subdata(in: lower..<upper), device: device,
                               info: info, start: start, session: session)
            try confirm(url, part)
            start = end
        }
    }

    private func receipt(_ bytes: Data, device: UUID, ring: UInt64, dropped: UInt64,
                         start: UInt64?) throws -> Receipt {
        let times: [UInt32]
        let counts: [Int]
        let end: UInt64?
        if let start {
            let records = try RingRecords(bytes)
            guard records.counts.count <= RingRead.window,
                  start <= UInt64.max - UInt64(records.counts.count) else { throw RingError.incomplete }
            times = records.timestamps
            counts = records.counts
            end = start + UInt64(counts.count)
        } else {
            let log = try JSONDecoder().decode(LiveLog.self, from: bytes)
            times = []
            counts = [log.packets.count]
            end = nil
        }
        var identity = Data(device.uuidString.utf8)
        identity.put(ring)
        identity.put(dropped)
        identity.put(start ?? UInt64.max)
        identity.append(bytes)
        return Receipt(device: device, ring: ring, dropped: dropped, start: start, end: end,
                       timestamps: times, frameCounts: counts, bytes: bytes.count,
                       sha256: Data(SHA256.hash(data: identity)))
    }

    func index(_ url: URL) throws -> Receipt {
        try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: url.appendingPathComponent("index.json")))
    }

    func verified(_ url: URL) throws -> (Receipt, Data) {
        let saved = try index(url)
        let bytes = try Data(contentsOf: url.appendingPathComponent("packets.bin"))
        let actual = try receipt(bytes, device: saved.device, ring: saved.ring, dropped: saved.dropped,
                                 start: saved.start)
        guard saved == actual else { throw RingError.incomplete }
        return (saved, bytes)
    }

    func advance(_ url: URL, device: UUID, info: RingInfo, limit: UInt64) throws -> Data {
        let (index, bytes) = try verified(url)
        guard index.device == device, index.ring == info.ring,
              let start = index.start, let end = index.end,
              start <= info.read, end <= limit else { throw RingError.changed }
        try RingRecords(bytes).validateDecoding()
        return try info.advance(to: end)
    }

    /// Rebuild a replay candidate list after a lost ACK or process death.
    /// Candidates never authorize an advance without re-hashing the saved bytes.
    func candidates(device: UUID, info: RingInfo) throws -> [URL] {
        var matches = [URL]()
        for session in try sessions() {
            for url in try chunks(session) {
                guard let index = try? index(url), index.device == device, index.ring == info.ring,
                      let end = index.end, end > info.read, end <= info.write else { continue }
                matches.append(url)
            }
        }
        return matches
    }

    func render(_ id: UUID) throws -> URL? {
        let url = wav(id)
        let chunks = try chunks(id)
        guard !chunks.isEmpty else { return nil }
        let stage = root.appendingPathComponent(".\(UUID()).wav")
        var writer: OpusWriter?
        var live = LivePackets()
        var prior: Receipt?
        func write(_ packet: Data) throws {
            if writer == nil { writer = try OpusWriter(url: stage) }
            try writer?.append(packet)
        }
        for chunk in chunks {
            let (index, bytes) = try verified(chunk)
            if let prior {
                guard prior.device == index.device, prior.ring == index.ring,
                      prior.end == index.start else { throw RingError.changed }
            }
            prior = index
            if index.start != nil {
                for packet in try RingRecords(bytes).packets { try write(packet) }
            } else {
                let log = try JSONDecoder().decode(LiveLog.self, from: bytes)
                for packet in log.packets { try live.receive(packet.bytes) }
                for packet in live.takePackets() { try write(packet) }
            }
        }
        try live.finish()
        for packet in live.packets { try write(packet) }
        guard let writer else { return nil }
        try writer.finish()
        if store.files.fileExists(atPath: url.path) {
            guard store.files.contentsEqual(atPath: stage.path, andPath: url.path) else { throw StoreError.conflict }
            try store.files.removeItem(at: stage)
        } else {
            try store.commit(stage, as: url)
        }
        return url
    }
}
