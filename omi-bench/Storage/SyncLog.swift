import Foundation

struct SyncLog: Sendable {
    enum Event: String, Codable, Sendable {
        case launch, foreground, background
        case refreshRequested, processingRequested, scheduleFailed
        case refreshPending, processingPending
        case refreshWake, processingWake, continuedWake, handoff
        case connected, disconnected, restored, busy, quiet
        case passStarted, passFinished, passFailed
        case recordsSaved, clipSaved, saveFailed, staged
        case latestSaved, historySaved
        case backupCheck, backupWaiting, backupMismatch, backupTimeout
        case releaseRequested, releaseVerified, releaseFailed
        case storageFull, storageAcknowledged
        case wakeFinished, wakeFailed, expired, skipped, cancelled
    }

    struct Entry: Identifiable, Codable, Sendable {
        let id: UUID
        let date: Date
        let event: Event
        let records: Int
        let pending: UInt64?
        let background: Bool
        // Oldest ring record at the check or request, or the confirmed new read position.
        let head: UInt64?
    }

    // The app and Bluetooth callbacks can open separate handles to the same history.
    private static let lock = NSLock()
    private static let maximumBytes: UInt64 = 256 * 1024
    private let file: URL

    init(root: URL) {
        file = root.appendingPathComponent(".sync-history.jsonl")
    }

    func record(_ event: Event, records: Int = 0, pending: UInt64? = nil, background: Bool = false,
                head: UInt64? = nil) {
        Self.lock.withLock {
            let entry = Entry(id: UUID(), date: Date(), event: event, records: records,
                              pending: pending, background: background, head: head)
            guard var line = try? JSONEncoder().encode(entry) else { return }
            line.append(0x0a)
            do {
                guard FileManager.default.fileExists(atPath: file.path) else {
                    try line.write(to: file, options: .atomic)
                    return
                }
                let handle = try FileHandle(forUpdating: file)
                defer { try? handle.close() }
                let size = try handle.seekToEnd()
                if size + UInt64(line.count) + 1 > Self.maximumBytes {
                    // Keep the newest complete entries and leave room for future appends.
                    var history = Data()
                    let encoder = JSONEncoder()
                    for previous in read(from: handle, size: size, limit: 512).reversed() {
                        history.append(try encoder.encode(previous))
                        history.append(0x0a)
                    }
                    history.append(line)
                    try history.write(to: file, options: .atomic)
                    return
                }
                if size > 0 {
                    try handle.seek(toOffset: size - 1)
                    if try handle.read(upToCount: 1)?.first != 0x0a {
                        // Isolate a partial write left by an interrupted process.
                        line.insert(0x0a, at: 0)
                    }
                }
                try handle.write(contentsOf: line)
            } catch {
                // Diagnostics must never interrupt a transfer.
            }
        }
    }

    func recent(limit: Int = 100) -> [Entry] {
        Self.lock.withLock {
            guard limit > 0, let handle = try? FileHandle(forReadingFrom: file) else { return [] }
            defer { try? handle.close() }
            guard let size = try? handle.seekToEnd() else { return [] }
            return read(from: handle, size: size, limit: limit)
        }
    }

    private func read(from handle: FileHandle, size: UInt64, limit: Int) -> [Entry] {
        let count = min(size, Self.maximumBytes)
        let decoder = JSONDecoder()
        do {
            try handle.seek(toOffset: size - count)
            guard let data = try handle.read(upToCount: Int(count)) else { return [] }
            var entries: [Entry] = []
            for line in data.split(separator: 0x0a).reversed() {
                guard let entry = try? decoder.decode(Entry.self, from: line) else { continue }
                entries.append(entry)
                if entries.count == limit { break }
            }
            return entries
        } catch {
            return []
        }
    }
}
