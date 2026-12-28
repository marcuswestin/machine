import AVFoundation
import XCTest
@testable import BenchCore

final class InsightsTests: XCTestCase {
    private func fixture() throws -> (RecordingStore, Recording, Transcript) {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try RecordingStore(root: root.appendingPathComponent("spool"))
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        let audio = root.appendingPathComponent("fixture.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let file = try AVAudioFile(forWriting: audio, settings: format.settings)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000))
        pcm.frameLength = 16_000
        try file.write(from: pcm)
        file.close()
        let clip = try store.importAudio(audio, source: "Fixture")
        let run = Transcript(recording: clip, engine: "Test", version: "1", elapsed: 1,
                             segments: [Segment(start: 0, end: 0.9, speaker: "A", text: "Hej!")])
        try store.save(run)
        return (store, clip, run)
    }

    func testAnalysisAfterPublication() throws {
        let (store, clip, run) = try fixture()
        let folder = store.root.deletingLastPathComponent()
        try store.selectFolder(folder)
        _ = try store.publish(clip)
        XCTAssertNil(try store.insights(for: run))
        let insights = Insights(summary: "Greeting", topics: ["Swedish"],
                                events: [Moment(title: "Hej!", start: 0, end: 0.9)])
        let changed = expectation(forNotification: RecordingStore.changed, object: nil) {
            $0.object as? UUID == clip.id
        }
        try store.saveInsights(insights, for: run)
        wait(for: [changed], timeout: 1)
        let reopened = try RecordingStore(root: store.root)
        XCTAssertEqual(try reopened.insights(for: run), insights)
        XCTAssertEqual(try reopened.results(clip), [run])
        try reopened.saveInsights(insights, for: run)
        XCTAssertThrowsError(try reopened.saveInsights(Insights(summary: "Replacement", topics: [], events: []),
                                                      for: run))
        XCTAssertEqual(try reopened.status(clip), .pending)
        _ = try reopened.publish(clip)
        let destination = folder.appendingPathComponent("Omi Recordings")
            .appendingPathComponent(try store.relativePath(clip))
            .appendingPathComponent("\(run.id).insights.json")
        let data = try Data(contentsOf: destination)
        XCTAssertEqual(try JSONDecoder().decode(Insights.self, from: data), insights)
    }

    func testNewRunKeepsEarlierAnalysisInHistoryOnly() throws {
        let (store, clip, run) = try fixture()
        let insights = Insights(summary: "Greeting", topics: ["Swedish"], events: [])
        try store.saveInsights(insights, for: run)
        let newer = Transcript(recording: clip, engine: "New", version: "2", elapsed: 1,
                               segments: [Segment(start: 0, end: 1, speaker: nil, text: "New words")])
        try store.save(newer)
        let item = try XCTUnwrap(Conversation.load(store).first)
        XCTAssertEqual(item.insights, insights)
        XCTAssertEqual(item.preview, "New words")
        XCTAssertNil(try store.insights(for: newer))
    }

    func testInvalidAnalysisAndMissingRun() throws {
        let (store, clip, run) = try fixture()
        for event in [Moment(title: "Late", start: 0, end: 2),
                      Moment(title: "Reversed", start: 0.5, end: 0.2),
                      Moment(title: "Invalid", start: .nan, end: 0.5)] {
            XCTAssertThrowsError(try store.saveInsights(Insights(summary: "Test", topics: [], events: [event]),
                                                       for: run))
        }
        let other = Transcript(recording: clip, engine: "Test", version: "1", elapsed: 1, segments: run.segments)
        XCTAssertThrowsError(try store.saveInsights(Insights(summary: "Test", topics: [], events: []), for: other))
        XCTAssertNil(try store.insights(for: run))
    }
}
