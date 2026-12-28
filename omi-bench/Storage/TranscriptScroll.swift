struct TranscriptScroll {
    private(set) var following: Bool
    private(set) var hasNewContent = false
    private(set) var userScrolling = false

    init(focused: Bool) {
        following = !focused
    }

    mutating func userMoved(nearBottom: Bool) {
        following = nearBottom
        if nearBottom { hasNewContent = false }
    }

    mutating func phaseChanged(userDriven: Bool, nearBottom: Bool) {
        if userDriven || userScrolling { userMoved(nearBottom: nearBottom) }
        userScrolling = userDriven
    }

    // Changes in row height and safe-area insets can arrive after the first
    // scroll. Idle geometry alone must never resume following a focused line.
    mutating func geometryChanged(resized: Bool, nearBottom: Bool, atBottom: Bool) -> Bool {
        if userScrolling {
            userMoved(nearBottom: nearBottom)
            return false
        }
        return resized && following && !atBottom
    }

    mutating func contentArrived() -> Bool {
        hasNewContent = !following
        return following && !userScrolling
    }

    mutating func jumpToLatest() {
        userMoved(nearBottom: true)
    }
}
