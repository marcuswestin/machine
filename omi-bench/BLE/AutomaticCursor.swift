import Foundation

/// The exclusive head at opt-in can still contain a partially packed record.
/// Skip it even when the ring is empty. Never infer permission from old receipts.
struct AutomaticCursor: Codable, Equatable {
    let device: UUID
    let ring: UInt64
    private(set) var next: UInt64
    private(set) var skipped: UInt64 = 0

    init(device: UUID, info: RingInfo) throws {
        guard info.write < UInt64.max else { throw RingError.changed }
        self.device = device
        ring = info.ring
        next = info.write + 1
    }

    mutating func read(device: UUID, info: RingInfo, limit: UInt64) throws -> RingRead? {
        guard device == self.device, info.ring == ring, next <= info.write || next - info.write == 1 else {
            throw RingError.changed
        }
        if next < info.read {
            skipped += info.read - next
            next = info.read
        }
        let end = min(limit, info.write)
        guard next < end else { return nil }
        return try RingRead(start: next, end: next + min(end - next, RingRead.window))
    }

    mutating func confirm(_ url: URL, spool: Spool, info: RingInfo, range: RingRead) throws {
        let (receipt, data) = try spool.verified(url)
        guard info.ring == ring, receipt.device == device, receipt.ring == ring,
              receipt.start == next, receipt.start == range.start,
              receipt.end == range.end, range.start >= info.read, range.end <= info.write else {
            throw RingError.changed
        }
        let records = try RingRecords(data)
        guard !records.packets.isEmpty else { throw RingError.incomplete }
        try records.validateDecoding()
        next = range.end
    }
}

extension Spool {
    var automaticURL: URL { root.appendingPathComponent(".automatic.json") }

    func saveCursor(_ cursor: AutomaticCursor) throws {
        try JSONEncoder().encode(cursor).write(to: automaticURL, options: .atomic)
        let handle = try FileHandle(forWritingTo: automaticURL)
        defer { try? handle.close() }
        try handle.synchronize()
        try store.flushDirectory(root)
    }

    func loadCursor() throws -> AutomaticCursor? {
        guard store.files.fileExists(atPath: automaticURL.path) else { return nil }
        return try JSONDecoder().decode(AutomaticCursor.self, from: Data(contentsOf: automaticURL))
    }

    func clearCursor() throws {
        guard store.files.fileExists(atPath: automaticURL.path) else { return }
        try store.files.removeItem(at: automaticURL)
        try store.flushDirectory(root)
    }
}
