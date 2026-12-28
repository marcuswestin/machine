import Foundation

// INFO flushes buffered SD writes. The transport can still hold a partially
// packed record for a second, so require two observations of the same head.
struct CaptureMonitor {
    private var head: RingPosition?
    private var first: TimeInterval = 0
    private var last: TimeInterval = 0
    private var lastMute = false
    private var skipped: UInt64 = 0

    mutating func observe(_ info: RingInfo, cursor: AutomaticCursor?, muted: Bool?,
                          time: Date, uptime: TimeInterval) -> CaptureCheck? {
        guard let cursor, let muted, cursor.ring == info.ring, cursor.next == info.write else {
            self = CaptureMonitor()
            return nil
        }
        let position = RingPosition(device: cursor.device, ring: info.ring,
                                    next: info.write, dropped: info.dropped)
        // The bridge normally polls every 15 seconds. Treat a suspended app
        // or interrupted connection as a new observation, even at the same head.
        if head != position || uptime < last || uptime - last > 40 || muted != lastMute || skipped != cursor.skipped {
            head = position
            first = uptime
            last = uptime
            lastMute = muted
            skipped = cursor.skipped
            return nil
        }
        last = uptime
        let elapsed = uptime - first
        guard elapsed >= 2 else { return nil }
        return CaptureCheck(position: position, time: time, muted: muted, idleSeconds: elapsed)
    }
}
