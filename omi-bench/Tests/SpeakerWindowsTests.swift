import AVFoundation
import Synchronization
import XCTest
@testable import BenchCore

final class SpeakerWindowsTests: XCTestCase {
    private typealias Voice = SpeakerWindows.Voice
    private var store: RecordingStore!
    private var windows: SpeakerWindows!

    override func setUpWithError() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = try RecordingStore(root: root)
        windows = SpeakerWindows(store: store, version: "fixture")
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: store.root)
    }

    private func span(_ id: UUID, _ start: Double, _ end: Double, _ continuity: Continuity,
                      run: UUID? = nil) -> TimelineSpan {
        TimelineSpan(source: SourceRange(recordingID: id, runID: run, start: start, end: end),
                     date: nil, position: nil, continuity: continuity)
    }

    private func voice(_ start: Double, _ end: Double, _ speaker: String?, overlap: Bool = false) -> Voice {
        Voice(SpeakerWindows.frame(start)..<SpeakerWindows.frame(end), speaker, overlap: overlap)
    }

    private func recording(_ duration: Double, sample: Int16) throws -> Recording {
        let url = store.root.appendingPathComponent(UUID().uuidString + ".wav")
        let format = try XCTUnwrap(AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                                 channels: 1, interleaved: true))
        let file = try AVAudioFile(forWriting: url, settings: format.settings,
                                   commonFormat: .pcmFormatInt16, interleaved: true)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_000))
        let samples = try XCTUnwrap(buffer.int16ChannelData?[0])
        samples.initialize(repeating: sample, count: 16_000)
        var remaining = SpeakerWindows.frame(duration)
        while remaining > 0 {
            buffer.frameLength = AVAudioFrameCount(min(remaining, 16_000))
            try file.write(from: buffer)
            remaining -= Int(buffer.frameLength)
        }
        file.close()
        return try store.importAudio(url, source: "Fixture")
    }

    func testPlanUsesSourceOffsetsAndStopsAtDiscontinuities() throws {
        let a = UUID(), b = UUID()
        let chains = try SpeakerWindows.chains([
            span(a, 10, 270, .start), span(b, 3, 283, .pause), span(a, 0, 1, .gap),
            span(b, 0, 1, .overlap), span(a, 1, 2, .uncertain)
        ])
        XCTAssertEqual(chains.map(\.count), [2, 1, 1, 1])
        let plan = SpeakerWindows.plan(chains[0])
        XCTAssertEqual(plan.map(\.start), [0, 240 * 16_000])
        XCTAssertEqual(plan.map(\.count), [300 * 16_000, 300 * 16_000])
        XCTAssertEqual(plan[1].slices.map(\.frames), [(250 * 16_000)..<(270 * 16_000), (3 * 16_000)..<(283 * 16_000)])
        let long = SpeakerWindows.plan([span(a, 0, 540.5, .start)])
        XCTAssertEqual(long.map(\.count), [4_800_000, 4_800_000, 968_000])
    }

    func testMasksKeepUnlabeledAndSimultaneousSpeech() {
        let result = SpeakerWindows.classify([0, 1, 1, 2, 1, 0], frameDuration: 1,
                                             labels: [voice(1.5, 4.5, "a"), voice(4, 5, "b")],
                                             count: 96_000)
        XCTAssertEqual(result, [voice(1, 1.5, nil), voice(1.5, 3, "a"),
                                voice(3, 4.5, nil, overlap: true), voice(4.5, 5, "b")])
        XCTAssertEqual(SpeakerWindows.classify([0, 1], frameDuration: 1, labels: [], count: 24_000),
                       [voice(1, 1.5, nil)])
    }

    func testSharedSpeechReconcilesSwappedLabelsAndKeepsBothWindowsSpeech() {
        var turns = [voice(0, 5, "a"), voice(5, 10, "b"), voice(11, 12, nil)]
        SpeakerWindows.reconcile(&turns, [voice(2, 5, "y"), voice(5, 10, "x"),
                                          voice(10, 11, nil, overlap: true), voice(12, 15, "y"),
                                          voice(16, 18, "z")], shared: 32_000..<192_000)
        XCTAssertEqual(turns, [voice(0, 5, "a"), voice(5, 10, "b"), voice(10, 11, nil, overlap: true),
                               voice(11, 12, nil), voice(12, 15, "a"), voice(16, 18, "z")])
    }

    func testWeakAndManyToOneMatchesStayUnknown() {
        var turns = [voice(0, 3, "a"), voice(3, 6, "b"), voice(7, 8, "c")]
        SpeakerWindows.reconcile(&turns, [voice(0, 6, "x"), voice(7, 8, "y"),
                                          voice(9, 10, "x"), voice(11, 12, "y")], shared: 0..<128_000)
        XCTAssertEqual(turns, [voice(0, 6, nil), voice(7, 8, nil), voice(9, 10, nil), voice(11, 12, nil)])
    }

    func testNewSpeakerHeardOnlyInSecondWindowKeepsOwnIdentity() {
        var turns = [voice(0, 3, "first")]
        SpeakerWindows.reconcile(&turns, [voice(4, 8, "second")], shared: 32_000..<96_000)
        XCTAssertEqual(turns, [voice(0, 3, "first"), voice(4, 8, "second")])
    }

    func testDecodeAndProjectionAcrossClipsAndGaps() async throws {
        let a = try recording(2, sample: 8192)
        let b = try recording(2, sample: -8192)
        let spans = [span(a.id, 0.5, 1.5, .start), span(b.id, 0, 1, .contiguous),
                     span(b.id, 1, 2, .gap)]
        let evidence = try await windows.refine(spans, recordings: [a.id: a, b.id: b], force: true) { samples in
            if samples.count == 32_000 {
                XCTAssertEqual(samples[15_999], 0.25, accuracy: 0.001)
                XCTAssertEqual(samples[16_000], -0.25, accuracy: 0.001)
                return [self.voice(0.5, 1.5, "s")]
            }
            XCTAssertEqual(samples.count, 16_000)
            return [self.voice(0, 1, "s")]
        }
        XCTAssertEqual(evidence.covered, spans.map(\.source))
        XCTAssertEqual(evidence.turns.map(\.source), [span(a.id, 1, 1.5, .start).source,
                                                    span(b.id, 0, 0.5, .start).source, spans[2].source])
        XCTAssertEqual(evidence.turns[0].speaker, evidence.turns[1].speaker)
        XCTAssertNotEqual(evidence.turns[1].speaker, evidence.turns[2].speaker)
    }

    func testCompletedWindowAndGrowingTailSurviveRelaunch() async throws {
        let clip = try recording(400, sample: 0)
        let recordings = [clip.id: clip]
        var lengths: [Int] = []
        func refresh(_ end: Double, force: Bool) async throws -> SpeakerEvidence {
            let spans = [span(clip.id, 0, end, .start)]
            let reopened = SpeakerWindows(store: try RecordingStore(root: store.root), version: "fixture")
            return try await reopened.refine(spans, recordings: recordings, force: force) { samples in
                lengths.append(samples.count)
                return [self.voice(0, SpeakerWindows.seconds(samples.count), "s")]
            }
        }
        let first = try await refresh(310, force: false)
        XCTAssertEqual(first.covered.first?.end, 300)
        let forced = try await refresh(310, force: true)
        XCTAssertEqual(forced.covered.first?.end, 310)
        let pending = try await refresh(340, force: false)
        XCTAssertEqual(pending.covered.first?.end, 310)
        let extended = try await refresh(380, force: false)
        XCTAssertEqual(extended.covered.first?.end, 380)
        XCTAssertEqual(lengths, [300 * 16_000, 70 * 16_000, 140 * 16_000])
        let run = UUID()
        let updated = span(clip.id, 0, 380, .start, run: run)
        let relaunch = try SpeakerWindows(store: RecordingStore(root: store.root), version: "fixture").cached([updated])
        XCTAssertEqual(relaunch.covered, [updated.source])
        XCTAssertEqual(relaunch.turns.map(\.source), [updated.source])
        XCTAssertEqual(relaunch.turns.first?.speaker, first.turns.first?.speaker)
    }

    func testFailedClassificationPreservesOriginalsAndCachedSilence() async throws {
        let clip = try recording(2, sample: 0)
        let run = Transcript(recording: clip, engine: "Fixture", version: "1", elapsed: 0,
                             segments: [], failure: "No speech")
        try store.save(run)
        let original = try Data(contentsOf: store.wav(clip))
        let first = span(clip.id, 0, 1, .start)
        let second = span(clip.id, 1, 2, .gap)
        var calls = 0
        do {
            _ = try await windows.refine([first, second], recordings: [clip.id: clip], force: true) { _ in
                calls += 1
                if calls == 2 { throw StoreError.invalidResult }
                return []
            }
            XCTFail("The failed window should remain uncovered")
        } catch StoreError.invalidResult {}
        let saved = try windows.cached([first, second])
        XCTAssertEqual(saved.covered, [first.source])
        XCTAssertTrue(saved.turns.isEmpty)
        XCTAssertEqual(try store.results(clip), [run])
        XCTAssertEqual(try Data(contentsOf: store.wav(clip)), original)
    }

    func testFailedRebuildKeepsOldEvidenceUntilNewPassSucceeds() async throws {
        let clip = try recording(10, sample: 1024)
        let spans = [span(clip.id, 0, 10, .start)]
        let recordings = [clip.id: clip]
        let initial = try await windows.refine(spans, recordings: recordings, force: true) { audio in
            [.init(0..<audio.count, "A")]
        }
        do {
            _ = try await windows.rebuild(spans, recordings: recordings) { _ in throw StoreError.invalidAudio }
            XCTFail("Expected the failed pass to leave the old evidence active")
        } catch StoreError.invalidAudio {}
        XCTAssertEqual(try windows.active().cached(spans).turns, initial.turns)
        let updated = try await windows.rebuild(spans, recordings: recordings) { audio in
            [.init(0..<audio.count, "B")]
        }
        XCTAssertNotEqual(updated.turns, initial.turns)
        XCTAssertEqual(try windows.active().cached(spans).turns, updated.turns)
        XCTAssertEqual(try store.recordings(), [clip])
    }

    func testProgressTracksUncachedWindowsAndRebuilds() async throws {
        let a = try recording(1, sample: 0)
        let b = try recording(2, sample: 0)
        let recordings = [a.id: a, b.id: b]
        let spans = [span(a.id, 0, 1, .start), span(b.id, 0, 1, .contiguous), span(b.id, 1, 2, .gap)]
        let events = Mutex<[(Set<UUID>, Int)]>([])
        let report: @Sendable (Set<UUID>, Int) -> Void = { ids, percent in
            events.withLock { $0.append((ids, percent)) }
        }
        _ = try await windows.refine(spans, recordings: recordings, force: true, progress: report,
                                     shouldYield: { true }) { _ in [] }
        XCTAssertEqual(events.withLock { $0.map(\.0) }, [[a.id, b.id], [a.id, b.id]])
        XCTAssertEqual(events.withLock { $0.map(\.1) }, [0, 50])
        events.withLock { $0.removeAll() }
        _ = try await windows.refine(spans, recordings: recordings, force: true, progress: report) { _ in [] }
        XCTAssertEqual(events.withLock { $0.map(\.0) }, [[b.id], [b.id]])
        XCTAssertEqual(events.withLock { $0.map(\.1) }, [0, 100])
        events.withLock { $0.removeAll() }
        _ = try await windows.refine(spans, recordings: recordings, force: true, progress: report) { _ in [] }
        XCTAssertTrue(events.withLock { $0.isEmpty })
        _ = try await windows.rebuild(spans, recordings: recordings, progress: report) { _ in [] }
        XCTAssertEqual(events.withLock { $0.map(\.1) }, [0, 50, 50, 100])
    }

    func testYieldAfterPersistingFirstWindow() async throws {
        let clip = try recording(2, sample: 1024)
        let spans = [span(clip.id, 0, 1, .start), span(clip.id, 1, 2, .gap)]
        let partial = try await windows.refine(spans, recordings: [clip.id: clip], force: true,
                                               shouldYield: { true }) { _ in [] }
        XCTAssertEqual(partial.covered, [spans[0].source])
        let resumed = try await windows.refine(spans, recordings: [clip.id: clip], force: true) { _ in
            [self.voice(0, 1, "s")]
        }
        XCTAssertEqual(resumed.covered, spans.map(\.source))
        XCTAssertEqual(resumed.turns.map(\.source), [spans[1].source])
    }

    func testLongUnclockedReplayDoesNotCreateGroupsAtWindowSeams() async throws {
        let clip = try recording(780, sample: 4096)
        let transcript = Transcript(recording: clip, engine: "Fixture", version: "1", elapsed: 1,
                                    segments: [Segment(start: 0, end: 780, speaker: "Local", text: "Note")])
        let item = Conversation(clip: clip, date: clip.created, runs: [transcript], insights: nil)
        let position = RingPosition(device: UUID(), ring: 1, next: 1, dropped: 0)
        let source = SourceRange(recordingID: clip.id, runID: transcript.id, start: 0, end: 780)
        let spans = [TimelineSpan(source: source, date: nil, position: position, continuity: .uncertain)]
        var calls = 0
        let evidence = try await windows.refine(spans, recordings: [clip.id: clip], force: true) { samples in
            calls += 1
            return [self.voice(0, SpeakerWindows.seconds(samples.count), "local-\(calls)")]
        }
        XCTAssertEqual(calls, 3)
        XCTAssertEqual(evidence.turns.map(\.source), [source])
        let current = BoundaryDetector.evaluate(spans, items: [item], evidence: evidence, checks: [], now: Date())
        XCTAssertTrue(current.completed.isEmpty)
        XCTAssertEqual(current.current, [source])
        let check = CaptureCheck(position: position, time: Date(), muted: false, idleSeconds: 600)
        let reopened = try windows.cached(spans)
        let closed = BoundaryDetector.evaluate(spans, items: [item], evidence: reopened, checks: [check], now: Date())
        XCTAssertEqual(closed.completed.map(\.kind), [.monologue])
        XCTAssertEqual(closed.completed.first?.ranges, [source])
    }
}
