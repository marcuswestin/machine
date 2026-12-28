import Foundation
import XCTest
@testable import BenchCore

final class WorkQueueTests: XCTestCase {
    private var store: RecordingStore!
    private let epoch = 1_700_000_000.0

    override func setUpWithError() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = try RecordingStore(root: root)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
    }

    // Commit fixture audio with a controlled import time. Queue decisions must
    // survive process death and use saved time, even for late capture dates.
    private func ingest(_ offset: Double, source: String = "Omi pendant") throws -> Recording {
        let clip = Recording(id: UUID(), created: Date(timeIntervalSince1970: epoch + offset),
                             source: source, duration: 0.02)
        let stage = try store.stagingDirectory(in: store.root)
        let writer = try OpusWriter(url: stage.appendingPathComponent("audio.wav"))
        try writer.append(Data([0xb8, 0xff, 0xfe]))
        try writer.finish()
        try JSONEncoder().encode(clip).write(to: stage.appendingPathComponent("metadata.json"))
        try store.commit(stage, as: store.directory(clip.id))
        return clip
    }

    private func next(since: Double = 0, through: Double = 0, excluding: Set<UUID> = []) throws -> UUID? {
        let items = try Conversation.load(store)
        return WorkQueue.next(items, since: since, through: through, excluding: excluding)?.id
    }

    func testNewestEligibleWorkRespectsBothCutoffs() throws {
        let old = try ingest(1, source: "File.wav")
        let other = try ingest(5)
        let boundary = try ingest(10)
        let newer = try ingest(20)
        _ = try ingest(30, source: "File.wav")
        _ = try ingest(40, source: "Synthetic · solo")
        let since = epoch + 10
        let through = epoch + 20
        XCTAssertNil(try next())
        XCTAssertEqual(try next(since: since, through: through), newer.id)
        XCTAssertEqual(try next(since: since, through: through, excluding: [newer.id]), boundary.id)
        XCTAssertEqual(try next(since: since, through: through, excluding: [newer.id, boundary.id]), other.id)
        XCTAssertEqual(try next(through: through, excluding: [newer.id, boundary.id, other.id]), old.id)
        XCTAssertEqual(try next(through: through, excluding: [old.id, other.id, boundary.id]), newer.id)
        XCTAssertNil(try next(since: since, through: through, excluding: [old.id, other.id, boundary.id, newer.id]))
        XCTAssertNil(try next(since: epoch + 21))
    }

    func testIngestionDuringInferenceAndRecoveryAfterInterruptedCommit() throws {
        let pending = try ingest(1)
        XCTAssertEqual(try next(since: epoch), pending.id)
        let delayed = try ingest(2)
        let latest = try ingest(3)
        let run = Transcript(recording: pending, engine: "Fixture", version: "1", elapsed: 1,
                             segments: [Segment(start: 0, end: 0.02, speaker: nil, text: "Saved")])
        try store.save(run)
        XCTAssertEqual(try next(since: epoch), latest.id)
        let partial = try store.stagingDirectory(in: store.directory(latest.id))
        try Data("{".utf8).write(to: partial.appendingPathComponent("transcript.json"))
        XCTAssertEqual(try next(since: epoch, excluding: [latest.id]), delayed.id)
        store = try RecordingStore(root: store.root)
        XCTAssertEqual(try next(since: epoch), latest.id)
        let failed = Transcript(recording: latest, engine: "Fixture", version: "1", elapsed: 1,
                                segments: [], failure: "No speech was recognized.")
        try store.save(failed)
        XCTAssertEqual(try next(since: epoch), delayed.id)
        XCTAssertNil(try next(through: epoch + 5, excluding: [delayed.id]))
        XCTAssertEqual(try store.results(pending), [run])
        XCTAssertEqual(try store.results(latest), [failed])
    }

    func testContinuousImportsAlwaysTakeNewestThenDrainBacklogNewestFirst() throws {
        let old = try ingest(1, source: "File.wav")
        let first = try ingest(2)
        let second = try ingest(3)
        var attempted = Set<UUID>()
        for turn in 0..<3 {
            let live = try ingest(Double(4 + turn))
            XCTAssertEqual(try next(since: epoch + 2, through: epoch + 1, excluding: attempted), live.id)
            attempted.insert(live.id)
        }
        for expected in [second, first, old] {
            XCTAssertEqual(try next(since: epoch + 2, through: epoch + 1, excluding: attempted), expected.id)
            attempted.insert(expected.id)
        }
        XCTAssertNil(try next(since: epoch + 2, through: epoch + 1, excluding: attempted))
        XCTAssertEqual(try next(since: epoch + 2, excluding: attempted.subtracting([first.id, second.id])), second.id)
    }

    func testCaptureDateOverridesCommitOrderForAutomaticAndBackfillWork() throws {
        let first = try ingest(1)
        let second = try ingest(2)
        let items = [
            Conversation(clip: first, date: Date(timeIntervalSince1970: epoch + 100), runs: [], insights: nil),
            Conversation(clip: second, date: Date(timeIntervalSince1970: epoch - 100), runs: [], insights: nil)
        ]
        for order in [items, Array(items.reversed())] {
            XCTAssertEqual(WorkQueue.next(order, since: epoch, through: epoch + 2, excluding: [])?.id, first.id)
            XCTAssertEqual(WorkQueue.next(order, since: 0, through: epoch + 2, excluding: [])?.id, first.id)
        }
    }

    func testLiveCaptureWinsOverRecentlyImportedOlderAudioWhileBackfillStillAdvances() throws {
        let live = try ingest(1)
        let late = try ingest(2)
        let items = [
            Conversation(clip: live, date: live.created, runs: [], insights: nil),
            Conversation(clip: late, date: late.created.addingTimeInterval(-3600), runs: [], insights: nil)
        ]
        XCTAssertEqual(WorkQueue.next(items, since: epoch, through: 0, excluding: [])?.id, live.id)
        XCTAssertEqual(WorkQueue.next(items, since: epoch, through: 0, excluding: [live.id])?.id, late.id)
    }

    func testPhonePressesAreIndependentOfPendantAutomationAndReprocessInPlace() throws {
        let note = try ingest(1, source: "Monologue")
        let comment = try ingest(2, source: "Comment")
        XCTAssertEqual(try next(), comment.id)
        XCTAssertEqual(try next(excluding: [comment.id]), note.id)
        let originals = try Conversation.load(store)
        XCTAssertTrue(try Timeline.load(originals, store: store).isEmpty)
        let archive = GroupStore(store)
        let first = try XCTUnwrap(archive.reconcile(originals.compactMap(\.phoneMonologue)).first)
        XCTAssertEqual(first.draft.kind, .monologue)
        XCTAssertTrue(first.draft.segments.isEmpty)
        let run = Transcript(recording: note, engine: "Fixture", version: "1", elapsed: 1,
                             segments: [Segment(start: 0, end: 0.02, speaker: nil, text: "Idea")])
        try store.save(run)
        let updated = try archive.reconcile(Conversation.load(store).compactMap(\.phoneMonologue))
        XCTAssertEqual(updated.count, 1)
        XCTAssertEqual(updated.first?.id, first.id)
        XCTAssertEqual(updated.first?.draft.segments.first?.text, "Idea")
        XCTAssertEqual(try next(excluding: [comment.id]), nil)
    }

    func testExplicitRetryOnlyQueuesRequestedFailedClip() throws {
        let failed = try ingest(1)
        let other = try ingest(2)
        for clip in [failed, other] {
            try store.save(Transcript(recording: clip, engine: "Fixture", version: "1", elapsed: 1,
                                      segments: [], failure: "Failed"))
        }
        let items = try Conversation.load(store)
        XCTAssertNil(try next())
        XCTAssertEqual(WorkQueue.next(items, since: 0, through: 0, excluding: [], retry: [failed.id])?.id, failed.id)
        XCTAssertNil(WorkQueue.next(items, since: 0, through: 0, excluding: [failed.id], retry: [failed.id]))
    }
}
