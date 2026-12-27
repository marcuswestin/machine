/// Scoped to one app launch. A disconnect or Forget during use never interrupts the library.
struct PendantLaunch {
    private(set) var finished = false
    private var started = false

    mutating func shouldScan(verified: Bool, hasSelection: Bool) -> Bool {
        guard !started, !finished else { return false }
        started = true
        if verified { finish() }
        return !verified && !hasSelection
    }

    mutating func finish() { finished = true }
}
