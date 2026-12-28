struct TranscriptScroll {
    private(set) var following: Bool
    private(set) var hasNewContent = false
    private(set) var userScrolling = false

    init(focused: Bool) {
        following = !focused
    }

    mutating func userMoved(atBottom: Bool) {
        following = atBottom
        if atBottom { hasNewContent = false }
    }

    mutating func phaseChanged(userDriven: Bool, atBottom: Bool) {
        if userDriven || userScrolling { userMoved(atBottom: atBottom) }
        userScrolling = userDriven
    }

    // Changes in row height and safe-area insets can arrive after the first
    // scroll. Idle geometry alone must never resume following a focused line.
    mutating func geometryChanged(resized: Bool, atBottom: Bool) -> Bool {
        if userScrolling {
            userMoved(atBottom: atBottom)
            return false
        }
        return resized && following && !atBottom
    }

    mutating func contentArrived() -> Bool {
        hasNewContent = !following
        return following && !userScrolling
    }

    mutating func jumpToLatest() {
        userMoved(atBottom: true)
    }
}
