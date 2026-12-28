import AVFoundation
import XCTest
@testable import BenchCore

final class CommentTests: XCTestCase {
    private var root: URL!
    private var store: RecordingStore!
    private var audio: URL { root.appendingPathComponent("sample.wav") }

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = try RecordingStore(root: root.appendingPathComponent("library"))
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let file = try AVAudioFile(forWriting: audio, settings: format.settings)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000))
        pcm.frameLength = 16_000
        try file.write(from: pcm)
        file.close()
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    private func group(_ ranges: [SourceRange], kind: GroupKind = .monologue) -> SavedGroup {
        let draft = GroupDraft(kind: kind, ranges: ranges, evidence: "Test", segments: [])
        return SavedGroup(id: UUID(), revision: UUID(), draft: draft, insights: nil)
    }

    func testCommentFollowsOriginalAudioAcrossRestoreAndSplit() async throws {
        let source = try store.importAudio(audio, source: "Original")
        let second = try store.importAudio(audio, source: "Second")
        let initial = group([
            SourceRange(recordingID: source.id, runID: nil, start: 0, end: 0.5),
            SourceRange(recordingID: second.id, runID: nil, start: 0, end: 1)
        ], kind: .conversation)
        let clip = try store.importComment(audio, on: initial)
        XCTAssertEqual(try store.importComment(audio, on: initial, id: clip.id), clip)
        try store.selectFolder(root)
        _ = try store.publish(source)
        _ = try store.publish(second)
        _ = try store.publish(clip)

        let local = try RecordingStore(root: root.appendingPathComponent("restored"))
        try local.selectFolder(root.appendingPathComponent("Omi Recordings"))
        let count = try await PublicationQueue().restore(local)
        XCTAssertEqual(count, 3)
        let item = try Conversation.read(clip, store: local)
        XCTAssertEqual(item.comment?.groupID, initial.id)
        XCTAssertEqual(item.comment?.anchor.start, 0.25)
        XCTAssertTrue(item.isComment(on: initial))
        let newRun = UUID()
        let before = group([SourceRange(recordingID: second.id, runID: newRun, start: 0, end: 0.25)])
        let after = group([SourceRange(recordingID: second.id, runID: newRun, start: 0.25, end: 1)])
        XCTAssertFalse(item.isComment(on: before))
        XCTAssertTrue(item.isComment(on: after))
    }

    func testMissingLinkLeavesCommentReadable() throws {
        let clip = try store.importAudio(audio, source: "Comment")
        let item = try Conversation.read(clip, store: store)
        XCTAssertTrue(item.isComment)
        XCTAssertNil(item.comment)
        XCTAssertFalse(item.isComment(on: group([])))
    }
}
