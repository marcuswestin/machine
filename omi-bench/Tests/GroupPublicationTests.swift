import AVFoundation
import XCTest
@testable import BenchCore

final class GroupPublicationTests: XCTestCase {
    private var root: URL!
    private var store: RecordingStore!
    private var groups: GroupStore!
    private let queue = PublicationQueue()
    private let files = FileManager.default
    private var drive: URL { root.appendingPathComponent("Omi Recordings") }

    override func setUpWithError() throws {
        root = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        store = try RecordingStore(root: root.appendingPathComponent("library"))
        groups = GroupStore(store)
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let file = try AVAudioFile(forWriting: root.appendingPathComponent("test.wav"), settings: format.settings)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000))
        pcm.frameLength = 16_000
        try file.write(from: pcm)
        file.close()
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: root)
    }

    private func source(_ name: String = "Fixture") throws -> SourceRange {
        let clip = try store.importAudio(root.appendingPathComponent("test.wav"), source: name)
        let run = Transcript(recording: clip, engine: "Test", version: "1", elapsed: 1,
                             segments: [Segment(start: 0.25, end: 0.75, speaker: nil, text: "Hello")])
        try store.save(run)
        return SourceRange(recordingID: clip.id, runID: run.id, start: 0.25, end: 0.75)
    }

    private func draft(_ ranges: [SourceRange], evidence: String = "Confirmed mute") -> GroupDraft {
        GroupDraft(kind: .monologue, ranges: ranges, evidence: evidence,
                   segments: ranges.map { GroupLine(source: $0, text: "Hello", speaker: nil) })
    }

    private func folder(_ group: SavedGroup) -> URL {
        drive.appendingPathComponent("Groups/\(group.revision)")
    }

    func testRevisionAndLaterAnalysisSurviveReplay() async throws {
        let ranges = try [source(), source()]
        let initial = try XCTUnwrap(groups.reconcile([draft(ranges)]).first)
        try store.selectFolder(root)
        let states = try await queue.syncGroups(store, groups: [initial])
        XCTAssertEqual(states, [initial.revision: .unverified])
        let directory = folder(initial)
        let revision = directory.appendingPathComponent("revision.json")
        let copy = try Data(contentsOf: revision)
        let local = try groups.publicationFiles(for: initial)
        XCTAssertEqual(copy, try Data(contentsOf: local.revision))
        XCTAssertEqual(try store.children(directory).map(\.lastPathComponent), ["revision.json"])
        for range in ranges {
            let clip = try store.readRecording(range.recordingID)
            let destination = drive.appendingPathComponent(try store.relativePath(clip))
            let run = try XCTUnwrap(range.runID)
            XCTAssertTrue(files.fileExists(atPath: destination.appendingPathComponent("audio.wav").path))
            XCTAssertTrue(files.fileExists(atPath: destination.appendingPathComponent("\(run)/transcript.json").path))
        }
        let analysis = Insights(summary: "Greeting", topics: ["Hello"],
                                events: [Moment(title: "Greeting", start: 0.4, end: 0.6)])
        try groups.save(analysis, for: initial)
        let analyzed = try groups.activeGroups()
        let reopened = try RecordingStore(root: store.root)
        _ = try await queue.syncGroups(reopened, groups: analyzed)
        _ = try await queue.syncGroups(reopened, groups: analyzed)
        let insights = directory.appendingPathComponent("insights.json")
        let bytes = try Data(contentsOf: insights)
        XCTAssertEqual(try JSONDecoder().decode(Insights.self, from: bytes), analysis)
        XCTAssertEqual(try store.children(directory).count, 2)
        let replacement = try XCTUnwrap(groups.reconcile([draft(ranges, evidence: "Verified inactivity")]).first)
        XCTAssertEqual(replacement.id, initial.id)
        XCTAssertNotEqual(replacement.revision, initial.revision)
        _ = try await queue.syncGroups(reopened, groups: [replacement])
        XCTAssertEqual(try store.children(folder(replacement)).count, 1)
        XCTAssertEqual(try Data(contentsOf: revision), copy)
        XCTAssertEqual(try Data(contentsOf: insights), bytes)
    }

    func testRemoteLibraryReadsActiveGroupsAndQueuesOnlyUnprocessedClips() async throws {
        let range = try source()
        let group = try XCTUnwrap(groups.reconcile([draft([range])]).first)
        try store.selectFolder(root)
        _ = try await queue.syncGroups(store, groups: [group])
        try await queue.publishActiveGroups(store, revisions: [group.revision])

        let library = RemoteLibrary()
        let snapshot = try await library.scan(store, in: drive)
        XCTAssertEqual(snapshot.groups.map(\.revision), [group.revision])
        // The fixture has a transcript, so it must not be offered as a second
        // Mac job on a later scan.
        XCTAssertTrue(snapshot.jobs.isEmpty)
        XCTAssertEqual(try JSONDecoder().decode([UUID].self,
                         from: Data(contentsOf: drive.appendingPathComponent("Groups/active.json"))),
                       [group.revision])
    }

    func testDisabledAndMixedSyntheticGroupsCannotPublish() async throws {
        let real = try source()
        let group = try XCTUnwrap(groups.reconcile([draft([real])]).first)
        let disabled = try await queue.syncGroups(store, groups: [group])
        XCTAssertTrue(disabled.isEmpty)
        XCTAssertFalse(files.fileExists(atPath: drive.path))
        try store.selectFolder(root)
        let synthetic = try source("Synthetic · test")
        let mixed = try groups.reconcile([draft([real, synthetic])])
        let excluded = try await queue.syncGroups(store, groups: mixed)
        XCTAssertTrue(excluded.isEmpty)
        XCTAssertTrue(try store.children(drive).isEmpty)
        try store.stopPublishing()
        let stopped = try await queue.syncGroups(store, groups: [group])
        XCTAssertTrue(stopped.isEmpty)
        XCTAssertTrue(try store.children(drive).isEmpty)
    }

    func testBrokenReferencesAndConflictingCopiesCannotReplaceFiles() async throws {
        let range = try source()
        let group = try XCTUnwrap(groups.reconcile([draft([range])]).first)
        let run = try XCTUnwrap(range.runID)
        let local = store.directory(range.recordingID).appendingPathComponent(run.uuidString)
        let moved = root.appendingPathComponent("moved")
        try store.selectFolder(root)
        try files.moveItem(at: local, to: moved)
        do {
            _ = try await queue.syncGroups(store, groups: [group])
            XCTFail("A missing run should block publication")
        } catch StoreError.invalidResult {}
        XCTAssertFalse(files.fileExists(atPath: folder(group).path))
        try files.moveItem(at: moved, to: local)
        _ = try await queue.syncGroups(store, groups: [group])
        let revision = folder(group).appendingPathComponent("revision.json")
        let existing = Data("Different revision".utf8)
        try existing.write(to: revision)
        do {
            _ = try await queue.syncGroups(store, groups: [group])
            XCTFail("A conflicting revision should block publication")
        } catch StoreError.conflict {}
        XCTAssertEqual(try Data(contentsOf: revision), existing)
    }

    func testSingleRecordingSyncIgnoresUnrelatedDamagedMetadata() async throws {
        let range = try source()
        try files.createDirectory(at: store.directory(UUID()), withIntermediateDirectories: false)
        try store.selectFolder(root)
        let states = try await queue.sync(store, only: range.recordingID)
        XCTAssertEqual(states, [range.recordingID: .unverified])
    }
}
