import Foundation

struct PendantTapSequence {
    private(set) var stage = 0
    private(set) var deadline: TimeInterval?

    mutating func press(at now: TimeInterval) -> Int {
        if let deadline, now >= deadline { stage = 0 }
        deadline = nil
        stage = min(3, stage + 1)
        return stage
    }

    mutating func feedbackEnded(at now: TimeInterval, window: TimeInterval) {
        guard stage > 0 else { return }
        // The final stage can finish immediately after its last buzz.
        deadline = stage == 3 ? now : now + window
    }

    mutating func finish() -> Int? {
        guard stage > 0 else { return nil }
        let result = stage
        self = PendantTapSequence()
        return result
    }
}
