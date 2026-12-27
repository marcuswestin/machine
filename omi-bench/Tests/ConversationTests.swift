import Foundation
import XCTest
@testable import BenchCore

final class ConversationTests: XCTestCase {
    func testSearchAcrossRunsAndLocalSpeakerNames() throws {
        let clip = Recording(id: UUID(), created: Date(), source: "Fixture", duration: 45)
        let parts = [Segment(start: 1, end: 2, speaker: "S2", text: "Rīga"),
                     Segment(start: 5, end: 6, speaker: "S4", text: "Hej"),
                     Segment(start: 7, end: 8, speaker: "S2", text: "Hi")]
        let runs = ["First", "Second"].map { Transcript(recording: clip, engine: $0, version: "1", elapsed: 4, segments: parts) }
        let item = Conversation(clip: clip, date: clip.created, runs: runs, insights: nil)
        XCTAssertEqual(runs[0].aliases, ["S2":"Fox", "S4":"Otter"])
        XCTAssertEqual(item.matches(" RĪGA ").map(\.part.start), [1,1])
        XCTAssertEqual(item.matches("hej").map(\.run.engine), ["First", "Second"])
        XCTAssertTrue(item.matches(" ").isEmpty)
        XCTAssertEqual(Conversation.history([item]).first?.first?.offset, 0)
    }

    func testRelatedClipsAndDistinctMoments() {
        let date = Calendar.current.startOfDay(for: Date()).addingTimeInterval(3600)
        func entry(_ offset: Double, _ topic: String, _ events: [Moment]) -> Conversation {
            let clip = Recording(id: UUID(), created: date.addingTimeInterval(offset), source: "Fixture", duration: 30)
            return Conversation(clip: clip, date: clip.created, runs: [],
                                insights: Insights(summary: "Example", topics: [topic], events: events))
        }
        let first = entry(0, "Lunch", [Moment(title: "A", start: 0, end: 2), Moment(title: "B", start: 5, end: 9)])
        let next = entry(31, "lunch", [])
        let other = entry(62, "Work", [])
        let groups = Conversation.history([other, next, first])
        XCTAssertEqual(groups.map(\.count), [1,2,1])
        XCTAssertEqual(groups[1].map(\.source.id), [first.id, next.id])
        XCTAssertEqual(groups[1].first?.date, date.addingTimeInterval(5))
    }
}
