import Foundation
import XCTest
@testable import BenchCore

final class MessageThreadTests: XCTestCase {
    func testRecordingUsesRawSpeakerIDsAndPreservesEverySegment() {
        let clip = Recording(id: UUID(), created: Date(), source: "Fixture", duration: 10)
        let parts = [
            Segment(start: 0, end: 0.5, speaker: nil, text: "Hello"),
            Segment(start: 1, end: 2.5, speaker: "B", text: "Hej"),
            Segment(start: 2.5, end: 3, speaker: "B", text: " igen"),
            Segment(start: 3, end: 4, speaker: "A", text: "Rīga"),
            Segment(start: 4, end: 5, speaker: "C", text: "Hi"),
            Segment(start: 6, end: 7, speaker: "B", text: "Bye")
        ]
        let run = Transcript(recording: clip, engine: "Test", version: "1", elapsed: 1, segments: parts)
        XCTAssertEqual(run.aliases, ["B": "Fox", "A": "Otter", "C": "Panda"])
        let thread = MessageThread(run: run, names: ["A": "Sam", "B": "Sam"])
        XCTAssertTrue(thread.isMultiSpeaker)
        XCTAssertEqual(thread.messages.map(\.participant), [nil, 0, 0, 1, 2, 0])
        XCTAssertEqual(thread.messages.map(\.name), ["Unknown", "Sam", "Sam", "Sam", "Panda", "Sam"])
        XCTAssertEqual(thread.messages.map(\.text), parts.map(\.text))
        XCTAssertEqual(thread.messages.map(\.source), parts.map {
            SourceRange(recordingID: clip.id, runID: run.id, start: $0.start, end: $0.end)
        })
    }

    func testGroupPositionsSpanRecordingsAndUseFullThreadForPreview() {
        let first = SourceRange(recordingID: UUID(), runID: UUID(), start: 8, end: 9)
        let second = SourceRange(recordingID: UUID(), runID: UUID(), start: 0, end: 1)
        let third = SourceRange(recordingID: second.recordingID, runID: second.runID, start: 1, end: 2)
        let lines = [
            GroupLine(source: first, text: "Question", speaker: "Speaker 1"),
            GroupLine(source: second, text: "Answer", speaker: "Speaker 2"),
            GroupLine(source: third, text: "Follow-up", speaker: "Speaker 1")
        ]
        let thread = MessageThread(lines: lines)
        XCTAssertTrue(thread.isMultiSpeaker)
        XCTAssertEqual(thread.messages.map(\.source), [first, second, third])
        XCTAssertEqual(thread.messages.map(\.name), ["Speaker 1", "Speaker 2", "Speaker 1"])
        XCTAssertEqual(thread.messages.suffix(2).map(\.participant), [1, 0])
    }

    func testUnknownUsesWholeThreadContext() {
        let source = SourceRange(recordingID: UUID(), runID: nil, start: 0, end: 1)
        let unknown = GroupLine(source: source, text: "Hello", speaker: nil)
        let known = GroupLine(source: source, text: "Hi", speaker: "Fox")
        for lines in [[unknown], [unknown, known]] {
            let solo = MessageThread(lines: lines)
            XCTAssertFalse(solo.isMultiSpeaker)
            XCTAssertEqual(solo.messages.first?.name, "You")
            XCTAssertEqual(solo.messages.map(\.participant), lines.map { _ in 0 })

            let group = MessageThread(lines: lines, multipleParticipants: true)
            XCTAssertTrue(group.isMultiSpeaker)
            XCTAssertEqual(group.messages.first?.name, "Unknown")
            XCTAssertNil(group.messages.first?.participant)
        }
    }

    func testEvidenceCanIdentifySeveralSpeakersBeforeTranscriptSplits() {
        let id = UUID()
        let run = UUID()
        let first = SourceRange(recordingID: id, runID: run, start: 0, end: 1)
        let second = SourceRange(recordingID: id, runID: run, start: 1, end: 2)
        let evidence = SpeakerEvidence(turns: [
            SpeechTurn(source: first, speaker: "A", overlap: false),
            SpeechTurn(source: second, speaker: "B", overlap: false)
        ])
        XCTAssertFalse(evidence.hasMultipleSpeakers(in: [second]))
        XCTAssertTrue(evidence.hasMultipleSpeakers(in: [first, second]))
        let line = GroupLine(source: first, text: "Both voices", speaker: nil)
        let thread = MessageThread(lines: [line], multipleParticipants: evidence.hasMultipleSpeakers(in: [first, second]))
        XCTAssertNil(thread.messages.first?.participant)
    }
}
