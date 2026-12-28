import Foundation

/// The exclusive head at opt-in can still contain a partially packed record.
/// Skip it even when the ring is empty. Never infer permission from old receipts.
struct AutomaticCursor: Codable, Equatable {
    let device: UUID
    let ring: UInt64
    private(set) var next: UInt64
    private(set) var skipped: UInt64 = 0
    // Keep the sequential frontier separate from short samples near the writer.
    // Missing in older cursors. Every sample is a standalone one-window session.
    private var copiedAhead: [CopiedWindow]?

    private struct CopiedWindow: Codable, Equatable {
        let start, end: UInt64
        let session: UUID
        let sha256: Data
    }

    init(device: UUID, info: RingInfo) throws {
        guard info.write < UInt64.max else { throw RingError.changed }
        self.device = device
        ring = info.ring
        next = info.write + 1
    }

    func pendingRecords(in info: RingInfo, from lowerBound: UInt64 = 0, through head: UInt64? = nil) -> UInt64? {
        guard info.ring == ring, next <= info.write || next - info.write == 1,
              (copiedAhead?.last?.end ?? 0) <= info.write else { return nil }
        let start = max(next, info.read, lowerBound)
        let end = min(head ?? info.write, info.write)
        guard start < end else { return 0 }
        var available = end - start
        for window in copiedAhead ?? [] where window.end > start && window.start < end {
            available -= min(window.end, end) - max(start, window.start)
        }
        return available
    }

    func pendingRecords(in info: RingInfo, for span: TimelineSpan, overlapping batch: RingRead? = nil) -> UInt64 {
        guard span.continuity == .gap, let gap = span.gapRecords, let position = span.position,
              position.device == device, position.ring == ring, position.next <= info.write else { return 0 }
        let start = max(gap.lowerBound, batch?.start ?? gap.lowerBound)
        let end = min(gap.upperBound, batch?.end ?? gap.upperBound)
        return pendingRecords(in: info, from: start, through: end) ?? 0
    }

    func latestRead(device: UUID, info: RingInfo) throws -> RingRead? {
        guard device == self.device, let backlog = pendingRecords(in: info) else { throw RingError.changed }
        guard backlog >= RingRead.window * UInt64(AutomaticPass.windowsPerClip) * 2 else { return nil }
        let start = max(info.write - RingRead.window, copiedAhead?.last?.end ?? next)
        guard start > max(info.read, next), start < info.write else { return nil }
        return try RingRead(start: start, end: info.write)
    }

    mutating func read(device: UUID, info: RingInfo, limit: UInt64,
                       maxRecords: UInt64 = RingRead.window) throws -> RingRead? {
        guard maxRecords > 0, device == self.device, info.ring == ring, next <= info.write || next - info.write == 1,
              (copiedAhead?.last?.end ?? 0) <= info.write else {
            throw RingError.changed
        }
        // A ring overwrite can cross samples already stored locally. Count
        // only the missing records and keep the original coverage intact.
        consume(upTo: info.read)
        let end = min(limit, info.write, copiedAhead?.first?.start ?? info.write)
        guard next < end else { return nil }
        let stop = next + min(end - next, maxRecords)
        if maxRecords > RingRead.window { return try RingRead.batch(start: next, end: stop) }
        return try RingRead(start: next, end: stop)
    }

    private mutating func consume(upTo target: UInt64) {
        while let first = copiedAhead?.first, first.start <= max(target, next) {
            skipped += first.start - next
            next = first.end
            copiedAhead?.removeFirst()
        }
        if copiedAhead?.isEmpty == true { copiedAhead = nil }
        if next < target {
            skipped += target - next
            next = target
        }
    }

    mutating func confirm(_ url: URL, spool: Spool, info: RingInfo, range: RingRead,
                          latest: Bool = false) throws {
        let (receipt, data) = try spool.verified(url)
        guard info.ring == ring, receipt.device == device, receipt.ring == ring,
              receipt.start == range.start,
              receipt.end == range.end, range.start >= info.read, range.end <= info.write else {
            throw RingError.changed
        }
        let records = try RingRecords(data)
        guard !records.packets.isEmpty else { throw RingError.incomplete }
        try records.validateDecoding()
        if latest {
            guard range.start > next, range.start >= (copiedAhead?.last?.end ?? next),
                  let session = UUID(uuidString: url.deletingLastPathComponent().lastPathComponent),
                  url.deletingLastPathComponent() == spool.raw(session),
                  url.lastPathComponent == "00000000000000000000" else { throw RingError.changed }
            let saved = CopiedWindow(start: range.start, end: range.end, session: session, sha256: receipt.sha256)
            if copiedAhead == nil { copiedAhead = [] }
            copiedAhead?.append(saved)
        } else {
            guard range.start == next, range.end <= (copiedAhead?.first?.start ?? info.write) else {
                throw RingError.changed
            }
            next = range.end
            consume(upTo: next)
        }
    }

    // Refuse to skip an out-of-order sample if its session is missing,
    // malformed, or belongs to another ring after a restart.
    func verifyCopiedWindows(in spool: Spool) throws {
        var prior = next
        for window in copiedAhead ?? [] {
            guard window.start > next, window.start >= prior else { throw RingError.changed }
            let url = spool.raw(window.session).appendingPathComponent("00000000000000000000")
            let (receipt, _) = try spool.verified(url)
            guard receipt.device == device, receipt.ring == ring, receipt.start == window.start,
                  receipt.end == window.end, receipt.sha256 == window.sha256 else { throw RingError.changed }
            prior = window.end
        }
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
        let cursor = try JSONDecoder().decode(AutomaticCursor.self, from: Data(contentsOf: automaticURL))
        try cursor.verifyCopiedWindows(in: self)
        return cursor
    }

    func clearCursor() throws {
        guard store.files.fileExists(atPath: automaticURL.path) else { return }
        try store.files.removeItem(at: automaticURL)
        try store.flushDirectory(root)
    }
}
