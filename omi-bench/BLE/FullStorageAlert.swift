import Foundation

struct FullStorageAlert: Codable, Equatable {
    private struct Scope: Codable, Hashable {
        let device: UUID
        let ring: UInt64
    }

    private struct Episode: Codable, Equatable {
        var full = true
        // Acknowledgment clears the retry delay while retaining the full state.
        var delay: TimeInterval? = 2
        var due: Date?
    }

    private var current: Scope?
    private var episodes: [Scope: Episode] = [:]

    init() {}

    #if DEBUG
    init(testDevice: UUID, ring: UInt64) {
        let scope = Scope(device: testDevice, ring: ring)
        current = scope
        episodes[scope] = Episode()
    }
    #endif

    var pending: Bool {
        guard let current else { return false }
        return episodes[current]?.delay != nil
    }

    mutating func observe(device: UUID, info: RingInfo) {
        let scope = Scope(device: device, ring: info.ring)
        current = scope
        guard info.write - info.read == UInt64(info.capacity) else {
            // Freeing space re-arms the next episode without dismissing this one.
            episodes[scope]?.full = false
            return
        }
        if episodes[scope]?.full != true {
            episodes[scope] = Episode()
        }
    }

    mutating func acknowledge() {
        guard let current else { return }
        episodes[current]?.delay = nil
        episodes[current]?.due = nil
    }

    func remainingDelay(at now: Date) -> TimeInterval {
        guard let current, let due = episodes[current]?.due else { return 0 }
        return max(0, min(60, due.timeIntervalSince(now)))
    }

    mutating func nextDelay(at now: Date = Date()) -> TimeInterval {
        guard let current, let delay = episodes[current]?.delay else { return 2 }
        episodes[current]?.delay = min(delay * 2, 60)
        episodes[current]?.due = now.addingTimeInterval(delay)
        return delay
    }
}
