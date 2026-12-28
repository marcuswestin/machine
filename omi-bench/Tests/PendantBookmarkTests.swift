import Foundation
import XCTest
@testable import BenchCore

final class PendantBookmarkTests: XCTestCase {
    private let device = UUID()
    private let date = Date(timeIntervalSince1970: 1_700_000_000.25)

    private func span(_ seconds: Double, device: UUID? = nil, ring: UInt64 = 7,
                      continuity: Continuity = .start) -> TimelineSpan {
        let source = SourceRange(recordingID: UUID(), runID: UUID(), start: 10, end: 30)
        let position = RingPosition(device: device ?? self.device, ring: ring, next: 40, dropped: 0)
        return TimelineSpan(source: source, date: date.addingTimeInterval(seconds),
                            position: position, continuity: continuity)
    }

    func testTapAndHoldCreateDistinctBookmarksWithoutAffectingDoubleTap() throws {
        let tap = try XCTUnwrap(PendantBookmark(notification: Data([1, 0, 0, 0, 0, 0, 0, 0]),
                                                device: device, ring: 7, received: date))
        let hold = try XCTUnwrap(PendantBookmark(notification: Data([5, 0, 0, 0, 0, 0, 0, 0]),
                                                 device: device, ring: 7, received: date))
        XCTAssertEqual(tap.gesture, .tap)
        XCTAssertEqual(hold.gesture, .hold)
        XCTAssertEqual(hold.gesture.rawValue, "press-hold")
        XCTAssertEqual(tap.date, date.addingTimeInterval(-0.6))
        XCTAssertEqual(hold.date, date)
        for code: UInt8 in [0, 2, 3, 4] {
            XCTAssertNil(PendantBookmark(notification: Data([code, 0, 0, 0, 0, 0, 0, 0]),
                                         device: device, ring: 7, received: date))
        }
        XCTAssertNil(PendantBookmark(notification: Data([2, 0, 0, 0, 0, 0, 0, 0, 19, 0, 0, 0]),
                                     device: device, ring: 7, received: date))
    }

    func testTrailingReleaseDoesNotTurnAQuickTapIntoTwoBookmarks() {
        let tap = Data([1, 0, 0, 0, 0, 0, 0, 0])
        let double = Data([2, 0, 0, 0, 0, 0, 0, 0, 19, 0, 0, 0])
        let release = Data([5, 0, 0, 0, 0, 0, 0, 0])
        var filter = PendantGestureFilter()
        XCTAssertTrue(filter.accepts(release, at: 1))
        XCTAssertTrue(filter.accepts(tap, at: 2))
        XCTAssertFalse(filter.accepts(release, at: 2.36))
        XCTAssertTrue(filter.accepts(release, at: 3))
        XCTAssertTrue(filter.accepts(double, at: 4))
        XCTAssertFalse(filter.accepts(release, at: 4.04))
        XCTAssertTrue(filter.accepts(tap, at: 5))
        XCTAssertTrue(filter.accepts(release, at: 6))
        XCTAssertTrue(filter.accepts(tap, at: 7))
        XCTAssertFalse(filter.accepts(release, at: 8.636, delayedTap: true))
        XCTAssertTrue(filter.accepts(release, at: 9.5))
        XCTAssertTrue(filter.accepts(release, at: 10, delayedTap: true))
    }

    func testPendingUntilMatchingCaptureArrives() throws {
        let bookmark = PendantBookmark(device: device, ring: 7, date: date)
        let early = span(-50)
        let late = span(50)
        XCTAssertNil(bookmark.anchor(in: [late, early]))
        let backfill = span(-8, continuity: .gap)
        let result = try XCTUnwrap(bookmark.anchor(in: [late, backfill, early, backfill]))
        XCTAssertEqual(result.recordingID, backfill.source.recordingID)
        XCTAssertEqual(result.offset, 18)
        XCTAssertTrue(result.belongs(to: backfill.source))
    }

    func testFinalStageKeepsTheFirstPressIdentityAndCaptureTime() throws {
        let first = PendantBookmark(device: device, ring: 7, date: date)
        let final = first.atStage(3)
        XCTAssertEqual(final.id, first.id)
        XCTAssertEqual(final.date, first.date)
        XCTAssertEqual(final.gesture, .stage3)
        XCTAssertEqual(first.atStage(1).gesture, .stage1)
        XCTAssertEqual(first.atStage(2).gesture, .stage2)
        XCTAssertEqual(try JSONDecoder().decode(PendantBookmark.self, from: JSONEncoder().encode(final)), final)
    }

    func testOnlyVerifiedUnambiguousCaptureMatches() throws {
        let bookmark = PendantBookmark(device: device, ring: 7, date: date)
        let match = span(-1)
        let otherRing = span(-1, ring: 8)
        let otherDevice = span(-1, device: UUID())
        let undated = TimelineSpan(source: match.source, date: nil, position: match.position, continuity: .start)
        let unverified = TimelineSpan(source: match.source, date: date, position: nil, continuity: .uncertain)
        XCTAssertNil(bookmark.anchor(in: [otherRing, otherDevice, undated, unverified]))
        XCTAssertNil(bookmark.anchor(in: [match, span(-1, continuity: .overlap)]))
        XCTAssertNil(bookmark.anchor(in: [match, span(-1)]))
        let result = try XCTUnwrap(bookmark.anchor(in: [otherRing, otherDevice, match]))
        XCTAssertEqual(result.offset, 11)
        let unknownRing = PendantBookmark(device: device, ring: nil, date: date)
        XCTAssertNil(unknownRing.anchor(in: [match, otherRing]))
        XCTAssertEqual(unknownRing.anchor(in: [match, otherDevice]), result)
    }

    func testClipBoundsAndGapAreRespected() throws {
        let bookmark = PendantBookmark(device: device, ring: 7, date: date)
        let previous = span(-20)
        let next = span(0, continuity: .contiguous)
        XCTAssertEqual(bookmark.anchor(in: [previous, next])?.recordingID, next.source.recordingID)
        XCTAssertNil(bookmark.anchor(in: [span(-20.5), span(0.5)]))
        let ending = span(-19.5)
        XCTAssertEqual(bookmark.anchor(in: [ending])?.offset, 29.5)
    }

    func testRelaunchPreservesDisconnectedBookmarksAndLibraryIsolation() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let store = try RecordingStore(root: root.appendingPathComponent("Library"))
        XCTAssertTrue(try store.loadBookmarks().isEmpty)
        let bookmark = PendantBookmark(device: device, ring: nil, date: date)
        let second = PendantBookmark(device: device, ring: 7, date: date, gesture: .hold)
        try store.saveBookmarks([bookmark, second])
        let reopened = try RecordingStore(root: store.root)
        let restored = try reopened.loadBookmarks()
        XCTAssertEqual(restored, [bookmark, second])
        XCTAssertNil(restored.first?.anchor(in: [span(-30)]))
        XCTAssertNotNil(restored.first?.anchor(in: [span(-2)]))
        XCTAssertTrue(try reopened.children(reopened.root).isEmpty)
        XCTAssertTrue(try reopened.recordings().isEmpty)
        let separate = try RecordingStore(root: root.appendingPathComponent("Other"))
        XCTAssertTrue(try separate.loadBookmarks().isEmpty)
        try reopened.saveBookmarks([second])
        XCTAssertEqual(try store.loadBookmarks(), [second])
    }
}
