import Foundation

struct BatteryAlert: Codable, Equatable {
    private(set) var pending = false
    private var previous = 100

    mutating func observe(_ level: Int, charging: Bool) -> Int? {
        let old = previous
        previous = level
        if charging || level > 25 { pending = false }
        guard !charging, let threshold = [10, 25, 50].first(where: { old > $0 && level <= $0 }) else {
            return nil
        }
        pending = threshold <= 25
        return threshold
    }

    mutating func acknowledge() { pending = false }
}

struct FullStorageAlert: Codable, Equatable {
    private struct Scope: Codable, Hashable {
        let device: UUID
        let ring: UInt64
    }

    private struct Episode: Codable, Equatable {
        // Optional for alerts persisted before the two thresholds were introduced.
        var level: Int?
        var delay: TimeInterval? = 2
        var pulse: Int?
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
        let percent = 100 * (info.write - info.read) / UInt64(info.capacity)
        let level = percent >= 95 ? 95 : percent >= 85 ? 85 : 0
        if level > (episodes[scope]?.level ?? 0) {
            episodes[scope] = Episode(level: level)
        } else {
            // Falling below a threshold re-arms it without dismissing an active alert.
            episodes[scope]?.level = level
        }
    }

    mutating func acknowledge() {
        guard let current else { return }
        episodes[current]?.delay = nil
        episodes[current]?.due = nil
    }

    func remainingDelay(at now: Date) -> TimeInterval {
        guard let current, let due = episodes[current]?.due else { return 0 }
        return max(0, min(3.5, due.timeIntervalSince(now)))
    }

    mutating func nextDelay(at now: Date = Date()) -> TimeInterval {
        guard let current, let episode = episodes[current], episode.delay != nil else { return 0 }
        // Include the 500 ms motor time before the 200 ms or 3 s quiet interval.
        let pulse = ((episode.pulse ?? 0) + 1) % 3
        let delay = pulse == 0 ? 3.5 : 0.7
        episodes[current]?.pulse = pulse
        episodes[current]?.delay = delay
        episodes[current]?.due = now.addingTimeInterval(delay)
        return delay
    }
}
