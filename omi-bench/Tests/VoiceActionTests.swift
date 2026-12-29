import XCTest
@testable import BenchCore

final class VoiceActionTests: XCTestCase {
    func testDefinedCommandsAndExplicitDestinations() {
        XCTAssertEqual(VoiceCommand.interpret("Play Dreams by Fleetwood Mac on Spotify on the home Mac."),
                       .spotify(title: "Dreams", artist: "Fleetwood Mac", target: .home))
        XCTAssertEqual(VoiceCommand.interpret("Play Dreams on my iPhone"), .spotify(title: "Dreams", artist: nil, target: .phone))
        XCTAssertEqual(VoiceCommand.interpret("Open Calendar on my laptop"), .openApp(name: "Calendar", target: .nearby))
        XCTAssertEqual(VoiceCommand.interpret("Ask my Dot to draft an email"), .askDot(request: "draft an email"))
        XCTAssertEqual(VoiceCommand.interpret("Order a burrito from La Taqueria on DoorDash"),
                       .orderFood(service: .doorDash, restaurant: "La Taqueria", items: "a burrito"))
        XCTAssertEqual(VoiceCommand.interpret("Order sushi via Uber Eats"),
                       .orderFood(service: .uberEats, restaurant: nil, items: "sushi"))
        XCTAssertNil(VoiceCommand.interpret("We should play that song later"))
    }

    func testActionHistoryKeepsMarkerAndOutcomeTogether() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let store = try RecordingStore(root: root)
        let marker = PendantBookmark(device: UUID(), ring: 3, date: Date(), gesture: .stage1)
        var action = VoiceAction(marker: marker)
        try store.saveAction(action)
        action.status = .completed
        action.finished = Date()
        try store.saveAction(action)
        XCTAssertEqual(try store.loadActions(), [action])
        XCTAssertEqual(action.id, marker.id)
        XCTAssertTrue(try store.recordings().isEmpty)
    }
}
