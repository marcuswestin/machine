import Foundation
import XCTest
@testable import BenchCore

final class LibraryLocationTests: XCTestCase {
    private func recording() -> Conversation {
        let clip = Recording(id: UUID(), created: Date(), source: "Fixture", duration: 10)
        let run = Transcript(recording: clip, engine: "Test", version: "1", elapsed: 1,
                             segments: [Segment(start: 2, end: 5, speaker: "A", text: "Bridge")])
        return Conversation(clip: clip, date: clip.created, runs: [run], insights: nil)
    }

    private func group(_ item: Conversation) -> SavedGroup {
        let range = SourceRange(recordingID: item.id, runID: item.run?.id, start: 0, end: 10)
        let source = SourceRange(recordingID: item.id, runID: item.run?.id, start: 2, end: 5)
        let line = GroupLine(source: source, text: "Bridge", speaker: "A")
        let draft = GroupDraft(kind: .monologue, ranges: [range], evidence: "Fixture", segments: [line])
        let insights = Insights(summary: "The bridge", topics: ["Travel"],
                                events: [Moment(title: "Crossing", start: 3, end: 4)])
        return SavedGroup(id: UUID(), revision: UUID(), draft: draft, insights: insights)
    }

    func testRestoresLegacyMomentInTranscriptGapOnlyWhileStillPresent() throws {
        let original = recording()
        let run = try XCTUnwrap(original.run)
        let event = Moment(title: "Arrival", start: 6, end: 8)
        let insights = Insights(summary: "Arrival", topics: [], events: [event])
        let item = Conversation(clip: original.clip, date: original.date, runs: [run],
                                insights: insights, analysisRunID: run.id)
        let focus = SourceRange(recordingID: item.id, runID: run.id, start: event.start, end: event.end)
        var location = LibraryLocation()
        location.paths[1] = [.recording(id: item.id, focus: focus)]
        XCTAssertEqual(location.restored(items: [item], groups: []).paths[1], location.paths[1])
        XCTAssertEqual(location.restored(items: [original], groups: []).paths[1],
                       [.recording(id: item.id, focus: nil)])
    }

    func testRoundTripPreservesEachStackAndBrowseState() throws {
        let item = recording()
        let saved = group(item)
        let line = saved.draft.segments[0].source
        let moment = try XCTUnwrap(saved.insights?.events.first)
        let focus = try XCTUnwrap(saved.draft.playback(for: moment).first)
        var location = LibraryLocation()
        location.tab = 1
        location.query = "bridge"
        location.topic = "Travel"
        location.filter = .monologues
        location.showStorage = true
        location.paths = [
            [.group(id: saved.id, focus: line, momentIndex: nil), .recording(id: item.id, focus: nil)],
            [.group(id: saved.id, focus: focus, momentIndex: 0)],
            [.page(.status), .recording(id: item.id, focus: line)], []
        ]
        let data = try XCTUnwrap(location.encoded())
        let restored = LibraryLocation(data: data).restored(items: [item], groups: [saved])
        XCTAssertEqual(restored, location)
    }

    func testCorruptDataAndInvalidTabShape() {
        XCTAssertEqual(LibraryLocation(data: nil), LibraryLocation())
        XCTAssertEqual(LibraryLocation(data: Data("{}".utf8)), LibraryLocation())
        XCTAssertEqual(LibraryLocation(data: Data("invalid".utf8)), LibraryLocation())
        var location = LibraryLocation()
        location.tab = Int.max
        location.topic = "Gone"
        location.paths = [[.group(id: nil, focus: nil, momentIndex: nil)]]
        let restored = location.restored(items: [], groups: [])
        XCTAssertEqual(restored.tab, LibraryLocation.current)
        XCTAssertNil(restored.topic)
        XCTAssertEqual(restored.paths, [[], [], [], []])
    }

    func testCurrentIsDefaultAndMigratesAnOpenRecordingFromHistory() {
        let item = recording()
        let route = LibraryRoute.recording(id: item.id, focus: nil)
        var legacy = LibraryLocation()
        XCTAssertEqual(legacy.tab, LibraryLocation.current)
        legacy.tab = 0
        legacy.paths = [[.group(id: nil, focus: nil, momentIndex: nil), route], [], []]
        let restored = legacy.restored(items: [item], groups: [])
        XCTAssertEqual(restored.tab, LibraryLocation.current)
        XCTAssertEqual(restored.paths, [[], [], [], [route]])
    }

    func testMissingDestinationsRemoveOnlyTheirTails() {
        let item = recording()
        let saved = group(item)
        let detail = LibraryRoute.group(id: saved.id, focus: nil, momentIndex: nil)
        var location = LibraryLocation()
        location.paths = [
            [.group(id: UUID(), focus: nil, momentIndex: nil), .recording(id: item.id, focus: nil)],
            [detail, .recording(id: UUID(), focus: nil), .page(.models)],
            [.page(.voices), .page(.pendant)]
        ]
        XCTAssertEqual(location.restored(items: [item], groups: [saved]).paths,
                       [[], [detail], [.page(.voices)], []])
    }

    func testInvalidAnchorsKeepValidDetails() {
        let item = recording()
        let saved = group(item)
        let stale = SourceRange(recordingID: item.id, runID: UUID(), start: 2, end: 5)
        let invalid = SourceRange(recordingID: item.id, runID: item.run?.id, start: 2, end: 11)
        let line = saved.draft.segments[0].source
        var location = LibraryLocation()
        location.paths = [
            [.group(id: saved.id, focus: stale, momentIndex: nil)],
            [.group(id: saved.id, focus: line, momentIndex: 0)],
            [.recording(id: item.id, focus: invalid)]
        ]
        XCTAssertEqual(location.restored(items: [item], groups: [saved]).paths, [
            [.group(id: saved.id, focus: nil, momentIndex: nil)],
            [.group(id: saved.id, focus: line, momentIndex: nil)],
            [.recording(id: item.id, focus: nil)], []
        ])
    }
}
