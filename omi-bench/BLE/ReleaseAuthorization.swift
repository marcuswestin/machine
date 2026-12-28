import Foundation

/// Consent applies only to this automatic cursor's pendant and ring. Record a
/// pending command before writing it so a lost ACK cannot trigger a blind retry.
struct ReleaseAuthorization: Codable, Equatable {
    let device: UUID
    let ring: UInt64
    private(set) var pending: Pending?

    struct Pending: Codable, Equatable {
        let end: UInt64
        let dropped: UInt64
        // Optional for commands saved before release counts were logged.
        let count: Int?
    }

    init(cursor: AutomaticCursor) {
        device = cursor.device
        ring = cursor.ring
    }

    func matches(_ cursor: AutomaticCursor) -> Bool {
        device == cursor.device && ring == cursor.ring
    }

    mutating func prepare(through end: UInt64, planned: RingInfo, fresh: RingInfo,
                          cursor: AutomaticCursor) throws -> Data {
        guard matches(cursor), pending == nil, planned.ring == ring, fresh.ring == ring,
              fresh.read == planned.read, fresh.dropped == planned.dropped,
              fresh.write >= planned.write, end <= planned.write, end <= cursor.next else {
            throw RingError.changed
        }
        let command = try fresh.advance(to: end)
        pending = Pending(end: end, dropped: fresh.dropped, count: Int(end - fresh.read))
        return command
    }

    mutating func reconcile(_ info: RingInfo) throws {
        guard let pending, info.ring == ring, info.read == pending.end, info.dropped == pending.dropped else {
            throw RingError.changed
        }
        self.pending = nil
    }
}

extension Spool {
    private var releaseURL: URL { root.appendingPathComponent(".release-authorization.json") }

    func loadRelease() throws -> ReleaseAuthorization? {
        guard store.files.fileExists(atPath: releaseURL.path) else { return nil }
        return try JSONDecoder().decode(ReleaseAuthorization.self, from: Data(contentsOf: releaseURL))
    }

    func saveRelease(_ release: ReleaseAuthorization?) throws {
        if let release {
            try JSONEncoder().encode(release).write(to: releaseURL, options: .atomic)
            let file = try FileHandle(forWritingTo: releaseURL)
            defer { try? file.close() }
            try file.synchronize()
        } else if store.files.fileExists(atPath: releaseURL.path) {
            try store.files.removeItem(at: releaseURL)
        }
        try store.flushDirectory(root)
    }
}
