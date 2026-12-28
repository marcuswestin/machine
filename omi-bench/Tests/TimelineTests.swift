import Foundation
import XCTest
@testable import BenchCore

final class TimelineTests: XCTestCase {
    private var store: RecordingStore!
    private var spool: Spool!
    private let device = UUID()
    private let epoch: UInt32 = 1_700_000_000

    override func setUpWithError() throws {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        store = try RecordingStore(root: root.appendingPathComponent("library"))
        spool = try Spool(root.appendingPathComponent("spool"))
    }

    private func clip(_ start: UInt64, _ times: [UInt32], imported: Double,
                      ring: UInt64 = 1, dropped: UInt64 = 0, frames: Int = 1) throws -> Conversation {
        var info = Data([2])
        info.put(UInt64(0))
        info.put(UInt64(100))
        info.put(UInt32(100))
        info.put(dropped)
        info.put(UInt16(RingInfo.bytes))
        info.append(contentsOf: [15, 1])
        info.put(ring)
        let id = UUID()
        var bytes = Data()
        for time in times {
            var record = Data()
            record.put(time)
            for _ in 0..<frames { record.append(contentsOf: [3, 0xb8, 0xff, 0xfe]) }
            record.append(Data(repeating: 0, count: RingInfo.bytes - record.count))
            bytes.append(record)
        }
        _ = try spool.save(bytes, device: device, info: RingInfo(info), start: start, session: id)
        let audio = try XCTUnwrap(spool.render(id))
        let stage = try store.stagingDirectory(in: store.root)
        try store.files.copyItem(at: spool.raw(id), to: stage.appendingPathComponent("raw"))
        let duration = try normalizeAudio(from: audio, to: stage.appendingPathComponent("audio.wav"))
        let created = Date(timeIntervalSince1970: Double(epoch) + imported)
        let recording = Recording(id: id, created: created, source: "Omi pendant", duration: duration)
        try JSONEncoder().encode(recording).write(to: stage.appendingPathComponent("metadata.json"))
        try store.commit(stage, as: store.directory(id))
        return Conversation(clip: recording, date: created, runs: [], insights: nil)
    }

    func testSequencePausesGapsAndClockUncertainty() throws {
        let later = try clip(9, [epoch + 701], imported: 800)
        let first = try clip(5, [epoch, epoch + 1, epoch + 601], imported: 900)
        let unknown = try clip(10, [0x80000001, 0], imported: 1000)
        let dropped = try clip(12, [epoch + 702], imported: 1001, dropped: 1)
        let spans = try Timeline.load([later, dropped, unknown, first], store: store)
        XCTAssertEqual(spans.map(\.source.recordingID), [first.id, first.id, later.id, unknown.id, dropped.id])
        XCTAssertEqual(spans.map(\.continuity), [.start, .pause, .gap, .contiguous, .gap])
        XCTAssertEqual(spans.map(\.position?.next), [7, 8, 10, 12, 13])
        XCTAssertEqual(spans.map(\.source.start), [0, 0.04, 0, 0, 0])
        XCTAssertEqual(spans.map(\.source.end), [0.04, 0.06, 0.02, 0.04, 0.02])
        XCTAssertNil(spans[3].date)
        XCTAssertEqual(try XCTUnwrap(spans[1].date).timeIntervalSince1970, Double(epoch) + 600.98, accuracy: 0.001)
    }

    func testSkippedRecordRangeSurvivesSpanMerge() throws {
        let first = try clip(1, [epoch], imported: 100)
        let merged = try clip(4, [epoch + 2, epoch + 3], imported: 101)
        let dropped = try clip(6, [epoch + 4], imported: 102, dropped: 1)
        let spans = try Timeline.load([first, merged, dropped], store: store)
        XCTAssertEqual(spans.map(\.continuity), [.start, .gap, .gap])
        XCTAssertEqual(spans.map(\.gapRecords), [nil, 2..<4, nil])
        XCTAssertEqual(spans[1].position?.next, 6)
    }

    func testFutureReceiptDoesNotJumpTheWorkQueue() throws {
        let future = try clip(1, [epoch + 301], imported: 100)
        let recent = try clip(2, [epoch + 102], imported: 101)
        let items = try Conversation.load(store)
        XCTAssertEqual(items.map(\.id), [recent.id, future.id])
        XCTAssertEqual(items[0].date, recent.clip.created.addingTimeInterval(1))
        XCTAssertEqual(items[1].date, future.clip.created)
        XCTAssertEqual(WorkQueue.next(items, since: Double(epoch), through: 0, excluding: [])?.id, recent.id)
        let spans = try Timeline.load(items, store: store)
        XCTAssertNil(spans.first?.date)
        XCTAssertNotNil(spans.last?.date)
    }

    func testCheckpointInsideALateTransferRetainsItsExactOffset() throws {
        let item = try clip(1, [epoch, epoch, epoch], imported: 100)
        let checkpoint = RingPosition(device: device, ring: 1, next: 3, dropped: 0)
        let spans = try Timeline.load([item], store: store, checkpoints: [checkpoint])
        XCTAssertEqual(spans.map(\.source.end), [0.04, 0.06])
        XCTAssertEqual(spans.first?.position, checkpoint)
        XCTAssertEqual(spans.last?.continuity, .contiguous)
    }

    func testPartialReplayKeepsFirstVerifiedPayloadAndMarksConflictingOverlap() throws {
        let first = try clip(1, [epoch, epoch], imported: 100)
        let repeatClip = try clip(2, [epoch + 1, epoch + 2], imported: 200, dropped: 3)
        let conflict = try clip(3, [epoch + 2], imported: 300, frames: 2)
        let otherRing = try clip(1, [epoch + 10], imported: 400, ring: 2)
        let items = [conflict, repeatClip, first, otherRing]
        let spans = try Timeline.load(items, store: store)
        XCTAssertEqual(spans.map(\.source.recordingID), [first.id, repeatClip.id, conflict.id, otherRing.id])
        XCTAssertEqual(spans.map(\.source.start), [0, 0.02, 0, 0])
        XCTAssertEqual(spans.map(\.continuity), [.start, .gap, .overlap, .start])
        XCTAssertEqual(try Timeline.load(items.reversed(), store: store).map(\.source), spans.map(\.source))
        XCTAssertEqual(try store.recordings().count, 4)
    }

    func testUnsequencedFilesAndClockReversalDoNotSupplySilence() throws {
        let item = try clip(1, [epoch + 100, epoch + 1, epoch + 90, epoch + 200], imported: 300)
        let file = Recording(id: UUID(), created: item.date, source: "File", duration: 3)
        let imported = Conversation(clip: file, date: file.created, runs: [], insights: nil)
        let spans = try Timeline.load([imported, item], store: store)
        XCTAssertEqual(spans.map(\.continuity), [.start, .uncertain, .uncertain, .contiguous, .uncertain])
        XCTAssertNil(spans[1].date)
        XCTAssertNil(spans[2].date)
        XCTAssertNotNil(spans[3].date)
        XCTAssertNil(spans[4].position)
    }

    func testConflictingSequenceCannotSupplyPauseOrContinuation() throws {
        let first = try clip(1, [epoch, epoch + 700], imported: 800)
        let conflict = try clip(2, [epoch + 700, epoch + 701], imported: 900, frames: 2)
        let spans = try Timeline.load([first, conflict], store: store)
        XCTAssertEqual(spans.map(\.continuity), [.start, .uncertain, .overlap, .uncertain])
        XCTAssertEqual(spans.map(\.source.start), [0, 0.02, 0, 0.04])
    }

    func testReplayedClockAndImpossibleElapsedAudio() throws {
        let first = try clip(1, [0], imported: 30)
        let dated = try clip(1, [epoch], imported: 60)
        let future = try clip(2, [epoch + 301], imported: 100)
        let spans = try Timeline.load([dated, future, first], store: store)
        XCTAssertEqual(spans.map(\.source.recordingID), [first.id, future.id])
        XCTAssertNotNil(spans[0].date)
        XCTAssertNil(spans[1].date)
        let stalled = try clip(1, [epoch, epoch, epoch], imported: 50, ring: 2, frames: 50)
        let clock = try Timeline.load([stalled], store: store)
        XCTAssertEqual(clock.map(\.continuity), [.start, .uncertain])
        XCTAssertNil(clock.last?.date)
    }

    func testChangedRunUsesCachedTimingAndTamperedPacketsCannotProveIdentity() throws {
        let item = try clip(1, [epoch], imported: 30)
        let run = Transcript(recording: item.clip, engine: "Test", version: "1", elapsed: 1,
                             segments: [Segment(start: 0, end: 0.02, speaker: nil, text: "Hi")])
        let failure = Transcript(recording: item.clip, engine: "Test", version: "2", elapsed: 1,
                                 segments: [], failure: "Failed")
        XCTAssertNil(try Timeline.load([item], store: store).first?.source.runID)
        let updated = Conversation(clip: item.clip, date: item.date, runs: [failure, run], insights: nil)
        XCTAssertEqual(try Timeline.load([updated], store: store).first?.source.runID, run.id)
        let packet = store.directory(item.id).appendingPathComponent("raw/00000000000000000000/packets.bin")
        var bytes = try Data(contentsOf: packet)
        bytes[bytes.count - 1] = 1
        try bytes.write(to: packet, options: .atomic)
        let verified = try clip(2, [epoch + 1], imported: 40)
        let spans = try Timeline.load([updated, verified], store: store)
        XCTAssertEqual(spans.map(\.source.recordingID), [verified.id, updated.id])
        XCTAssertNil(spans[0].issue)
        XCTAssertNotNil(spans[1].issue)
        XCTAssertEqual(spans[1].continuity, .uncertain)
        XCTAssertNil(spans[1].date)
        XCTAssertNil(spans[1].position)
        XCTAssertEqual(spans[1].source.runID, run.id)
    }

    private func draft(_ range: SourceRange, text: String = "Speech") -> GroupDraft {
        GroupDraft(kind: .monologue, ranges: [range], evidence: "Confirmed mute",
                   segments: [GroupLine(source: range, text: text, speaker: "A")])
    }

    func testRevisionReplayAndInterruptedPublication() throws {
        let item = try clip(1, [epoch, epoch], imported: 100)
        let source = try XCTUnwrap(Timeline.load([item], store: store).first?.source)
        let initial = draft(source)
        let groups = GroupStore(store)
        let original = try XCTUnwrap(groups.reconcile([initial, initial]).first)
        let insight = Insights(summary: "Speech", topics: [], events: [Moment(title: "Hi", start: 0, end: 0.04)])
        try groups.save(insight, for: original)
        try groups.save(insight, for: original)
        XCTAssertThrowsError(try groups.save(Insights(summary: "Other", topics: [], events: []), for: original))
        let reopened = GroupStore(try RecordingStore(root: store.root))
        XCTAssertEqual(try reopened.activeGroups().map(\.revision), [original.revision])
        let changed = try XCTUnwrap(reopened.reconcile([draft(source, text: "New")]).first)
        XCTAssertEqual(changed.id, original.id)
        XCTAssertNotEqual(changed.revision, original.revision)
        XCTAssertNil(changed.insights)
        let root = store.root.appendingPathComponent(".groups")
        try Data("{".utf8).write(to: root.appendingPathComponent(".interrupted.partial"))
        XCTAssertTrue(try reopened.reconcile([]).isEmpty)
        XCTAssertTrue(try reopened.activeGroups().isEmpty)
        let restored = try XCTUnwrap(reopened.reconcile([initial]).first)
        XCTAssertEqual(restored.revision, original.revision)
        XCTAssertEqual(restored.insights, insight)
        XCTAssertEqual(try store.recordings().map(\.id), [item.id])
    }

    func testSplitMergeAndChangedRunKeepStableDistinctGroupIDs() throws {
        let item = try clip(1, [epoch, epoch], imported: 100)
        let first = SourceRange(recordingID: item.id, runID: nil, start: 0, end: 0.02)
        let second = SourceRange(recordingID: item.id, runID: nil, start: 0.02, end: 0.04)
        let groups = GroupStore(store)
        let a = draft(first)
        let b = draft(second)
        let joined = GroupDraft(kind: .conversation, ranges: [first, second], evidence: "Exchange",
                                segments: a.segments + b.segments)
        let initial = try groups.reconcile([a])
        let merged = try groups.reconcile([joined])
        XCTAssertEqual(merged.map(\.id), initial.map(\.id))
        let split = try groups.reconcile([a, b])
        XCTAssertEqual(split.first?.revision, initial.first?.revision)
        XCTAssertEqual(Set(split.map(\.id)).count, 2)
        XCTAssertEqual(try groups.reconcile([joined]).map(\.revision), merged.map(\.revision))
        XCTAssertEqual(try groups.reconcile([a, b]).map(\.revision), split.map(\.revision))
        let clip = try XCTUnwrap(store.recordings().first)
        let run = Transcript(recording: clip, engine: "Test", version: "1", elapsed: 1,
                             segments: [Segment(start: 0, end: 0.02, speaker: nil, text: "Hi")])
        try store.save(run)
        let revised = draft(SourceRange(recordingID: item.id, runID: run.id, start: 0, end: 0.02))
        let updated = try groups.reconcile([revised, b])
        XCTAssertEqual(updated.map(\.id), split.map(\.id))
        XCTAssertNotEqual(updated.first?.revision, initial.first?.revision)
        let invalid = draft(SourceRange(recordingID: item.id, runID: UUID(), start: 0, end: 0.02))
        XCTAssertThrowsError(try groups.reconcile([invalid]))
        XCTAssertThrowsError(try groups.reconcile([joined, a]))
        XCTAssertEqual(try groups.activeGroups().map(\.revision), updated.map(\.revision))
    }

    func testHistoricalIDsCannotBeClaimedTwiceAfterBoundaryMoves() throws {
        let item = try clip(1, [epoch, epoch], imported: 100)
        let a = draft(SourceRange(recordingID: item.id, runID: nil, start: 0, end: 0.02))
        let b = draft(SourceRange(recordingID: item.id, runID: nil, start: 0.02, end: 0.04))
        let whole = draft(SourceRange(recordingID: item.id, runID: nil, start: 0, end: 0.04))
        let groups = GroupStore(store)
        let first = try groups.reconcile([a])
        _ = try groups.reconcile([whole])
        let last = try groups.reconcile([b])
        XCTAssertEqual(first.map(\.id), last.map(\.id))
        let split = try groups.reconcile([a, b])
        XCTAssertEqual(Set(split.map(\.id)).count, 2)
        XCTAssertEqual(try groups.reconcile([a, b]).map(\.revision), split.map(\.revision))
    }
}
