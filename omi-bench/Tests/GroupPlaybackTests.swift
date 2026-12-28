import XCTest
@testable import BenchCore

final class GroupPlaybackTests: XCTestCase {
    func testAnalysisOffsetsAndBoundedPlaybackAcrossRecordings() {
        let first = SourceRange(recordingID: UUID(), runID: UUID(), start: 5, end: 8)
        let next = SourceRange(recordingID: UUID(), runID: UUID(), start: 1, end: 4)
        let draft = GroupDraft(kind: .conversation, ranges: [first, next], evidence: "Test",
                               segments: [GroupLine(source: first, text: "One", speaker: "A"),
                                          GroupLine(source: next, text: "Two", speaker: "B")])
        XCTAssertEqual(draft.analysisSegments.map(\.start), [0, 3])
        XCTAssertEqual(draft.analysisSegments.map(\.end), [3, 6])
        XCTAssertEqual(draft.source(at: 3), next)
        XCTAssertNil(draft.source(at: 6))
        let parts = draft.playback(for: Moment(title: "Exchange", start: 2, end: 4))
        XCTAssertEqual(parts.map(\.recordingID), [first.recordingID, next.recordingID])
        XCTAssertEqual(parts.map(\.start), [7, 1])
        XCTAssertEqual(parts.map(\.end), [8, 2])
        XCTAssertEqual(draft.playback(for: Moment(title: "Cut", start: 0, end: 3)), [first])
    }
}
