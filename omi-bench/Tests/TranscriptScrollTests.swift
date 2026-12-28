import XCTest
@testable import BenchCore

final class TranscriptScrollTests: XCTestCase {
    func testLateLayoutChangesKeepTheTailVisibleWithoutRepeatedScrolls() {
        var scroll = TranscriptScroll(focused: false)
        XCTAssertTrue(scroll.geometryChanged(resized: true, nearBottom: true, atBottom: false))
        XCTAssertFalse(scroll.geometryChanged(resized: false, nearBottom: false, atBottom: false))
        XCTAssertTrue(scroll.geometryChanged(resized: true, nearBottom: false, atBottom: false))
        XCTAssertFalse(scroll.geometryChanged(resized: true, nearBottom: true, atBottom: true))
        XCTAssertTrue(scroll.following)
    }

    func testOnlyUserScrollCanResumeFollowingAfterFocusOrScrollback() {
        var scroll = TranscriptScroll(focused: true)
        XCTAssertFalse(scroll.geometryChanged(resized: true, nearBottom: true, atBottom: true))
        XCTAssertFalse(scroll.following)
        scroll.phaseChanged(userDriven: true, nearBottom: true)
        XCTAssertFalse(scroll.contentArrived())
        XCTAssertFalse(scroll.geometryChanged(resized: true, nearBottom: false, atBottom: false))
        scroll.phaseChanged(userDriven: false, nearBottom: false)
        XCTAssertFalse(scroll.geometryChanged(resized: true, nearBottom: true, atBottom: false))
        XCTAssertFalse(scroll.following)
        scroll.phaseChanged(userDriven: true, nearBottom: false)
        scroll.phaseChanged(userDriven: false, nearBottom: true)
        XCTAssertTrue(scroll.contentArrived())
    }

    func testScrollingAwayPausesUntilReturningToBottom() {
        var scroll = TranscriptScroll(focused: false)
        XCTAssertTrue(scroll.following)
        XCTAssertTrue(scroll.contentArrived())
        XCTAssertFalse(scroll.hasNewContent)

        scroll.userMoved(nearBottom: false)
        XCTAssertFalse(scroll.following)
        XCTAssertFalse(scroll.hasNewContent)
        XCTAssertFalse(scroll.contentArrived())
        XCTAssertTrue(scroll.hasNewContent)
        scroll.userMoved(nearBottom: false)
        XCTAssertTrue(scroll.hasNewContent)

        scroll.userMoved(nearBottom: true)
        XCTAssertTrue(scroll.following)
        XCTAssertFalse(scroll.hasNewContent)
        XCTAssertTrue(scroll.contentArrived())
    }

    func testFocusedOpeningStaysPutUntilJumpToLatest() {
        var scroll = TranscriptScroll(focused: true)
        XCTAssertFalse(scroll.following)
        XCTAssertFalse(scroll.hasNewContent)
        XCTAssertFalse(scroll.contentArrived())
        XCTAssertFalse(scroll.contentArrived())
        XCTAssertTrue(scroll.hasNewContent)

        scroll.jumpToLatest()
        XCTAssertTrue(scroll.following)
        XCTAssertFalse(scroll.hasNewContent)
        XCTAssertTrue(scroll.contentArrived())
    }
}
