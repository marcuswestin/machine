import XCTest
@testable import BenchCore

final class PendantTapSequenceTests: XCTestCase {
    func testIdleAndSingleCompletion() {
        var sequence = PendantTapSequence()
        sequence.feedbackEnded(at: 10, window: 2)
        XCTAssertEqual(sequence.stage, 0)
        XCTAssertNil(sequence.deadline)
        XCTAssertNil(sequence.finish())
        XCTAssertEqual(sequence.press(at: 15), 1)
        sequence.feedbackEnded(at: 16, window: 2)
        XCTAssertEqual(sequence.deadline, 18)
        XCTAssertEqual(sequence.finish(), 1)
        XCTAssertNil(sequence.finish())
        XCTAssertEqual(sequence.stage, 0)
        XCTAssertNil(sequence.deadline)
    }

    func testWindowStartsAtLastBuzzAndNextPressClearsIt() {
        var sequence = PendantTapSequence()
        XCTAssertEqual(sequence.press(at: 10), 1)
        XCTAssertNil(sequence.deadline)
        sequence.feedbackEnded(at: 12, window: 2)
        XCTAssertEqual(sequence.deadline, 14)
        XCTAssertEqual(sequence.press(at: 13.999), 2)
        XCTAssertNil(sequence.deadline)
        sequence.feedbackEnded(at: 16, window: 2)
        XCTAssertEqual(sequence.deadline, 18)
        XCTAssertEqual(sequence.finish(), 2)
    }

    func testExpiryAtOrAfterDeadlineStartsNewSequence() {
        for time in [13.0, 13.001] {
            var sequence = PendantTapSequence()
            XCTAssertEqual(sequence.press(at: 10), 1)
            sequence.feedbackEnded(at: 11, window: 2)
            XCTAssertEqual(sequence.press(at: time), 1)
            XCTAssertNil(sequence.deadline)
            XCTAssertEqual(sequence.finish(), 1)
        }
    }

    func testThirdBuzzOpensFourthStageWindow() {
        var sequence = PendantTapSequence()
        XCTAssertEqual(sequence.press(at: 10), 1)
        XCTAssertEqual(sequence.press(at: 11), 2)
        XCTAssertEqual(sequence.press(at: 12), 3)
        sequence.feedbackEnded(at: 13, window: 2)
        XCTAssertEqual(sequence.deadline, 15)
        XCTAssertEqual(sequence.press(at: 14.5), 4)
        XCTAssertEqual(sequence.finish(), 4)
        sequence.feedbackEnded(at: 14, window: 2)
        XCTAssertNil(sequence.deadline)
        XCTAssertNil(sequence.finish())
        XCTAssertEqual(sequence.press(at: 15), 1)
    }
}
