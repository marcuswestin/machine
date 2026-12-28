import AVFoundation
import XCTest
@testable import BenchCore

final class StorageTests: XCTestCase {
    private var root: URL!
    private var store: RecordingStore!
    private var audio: URL!
    private let files = FileManager.default

    override func setUpWithError() throws {
        root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        store = try RecordingStore(root: root.appendingPathComponent("spool"))
        audio = root.appendingPathComponent("fixture.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let file = try AVAudioFile(forWriting: audio, settings: settings)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 96_000))
        pcm.frameLength = 96_000
        for channel in 0..<2 {
            let samples = try XCTUnwrap(pcm.floatChannelData?[channel])
            for frame in 0..<96_000 {
                samples[frame] = Float(frame % 120) / 240 - 0.25
            }
        }
        try file.write(from: pcm)
        file.close()
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: root)
    }

    func testAudioAndRawSnapshotSurviveRetry() throws {
        let raw = root.appendingPathComponent("raw")
        try files.createDirectory(at: raw, withIntermediateDirectories: false)
        let packet = raw.appendingPathComponent("packet")
        try Data([7, 8, 9]).write(to: packet)
        let metadata = Data(#"{"sequence":7}"#.utf8)
        let id = UUID()
        let clip = try store.importAudio(audio, source: "Fixture", metadata: metadata, rawDirectory: raw, id: id)
        let reopened = try RecordingStore(root: store.root)
        XCTAssertEqual(try reopened.recordings(), [clip])
        XCTAssertEqual(try reopened.importAudio(audio, source: "Fixture", metadata: metadata,
                                                rawDirectory: raw, id: id), clip)
        let saved = reopened.directory(id)
        XCTAssertEqual(try Data(contentsOf: saved.appendingPathComponent("original.wav")), try Data(contentsOf: audio))
        XCTAssertEqual(try Data(contentsOf: saved.appendingPathComponent("raw/packet")), Data([7, 8, 9]))
        XCTAssertEqual(try Data(contentsOf: saved.appendingPathComponent("source.json")), metadata)
        let wav = try AVAudioFile(forReading: reopened.wav(clip))
        XCTAssertEqual(wav.fileFormat.sampleRate, 16_000)
        XCTAssertEqual(wav.fileFormat.channelCount, 1)
        XCTAssertEqual(wav.fileFormat.commonFormat, .pcmFormatInt16)
        XCTAssertEqual(clip.duration, 2, accuracy: 0.001)
        let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: wav.processingFormat, frameCapacity: 32_000))
        try wav.read(into: buffer)
        let samples = try XCTUnwrap(buffer.floatChannelData?[0])
        XCTAssertGreaterThan(abs(samples[30_000]), 0.01)
        try Data([1]).write(to: packet)
        XCTAssertThrowsError(try reopened.importAudio(audio, source: "Fixture", metadata: metadata,
                                                     rawDirectory: raw, id: id))
        XCTAssertEqual(try Data(contentsOf: saved.appendingPathComponent("raw/packet")), Data([7, 8, 9]))
    }

    func testFailedConversionRetainsOriginalAndHidesIncompleteRecording() throws {
        let broken = Data("incomplete".utf8)
        try broken.write(to: audio)
        XCTAssertThrowsError(try store.importAudio(audio, source: "Fixture"))
        XCTAssertTrue(try store.recordings().isEmpty)
        let stages = try files.contentsOfDirectory(at: store.root, includingPropertiesForKeys: nil)
        let stage = try XCTUnwrap(stages.first)
        XCTAssertEqual(try Data(contentsOf: stage.appendingPathComponent("original.wav")), broken)
    }

    func testModelRunsKeepSeparateResultsAndExactText() throws {
        let clip = try store.importAudio(audio, source: "Fixture")
        let original = try Data(contentsOf: store.wav(clip))
        let segments = [
            Segment(start: 0, end: 0.4, speaker: "A", text: "Hello!", confidence: 0.9),
            Segment(start: 0.4, end: 0.9, speaker: "A", text: "Hej!"),
            Segment(start: 0.8, end: 1.1, speaker: "B", text: "Labdien!", event: "laughter")
        ]
        let first = Transcript(recording: clip, engine: "Example", version: "1", elapsed: 1, segments: segments)
        let second = Transcript(recording: clip, engine: "Other", version: "2", elapsed: 2, segments: segments)
        let retry = Transcript(recording: clip, engine: "Example", version: "1", elapsed: 3, segments: segments)
        let failure = Transcript(recording: clip, engine: "Example", version: "1", elapsed: 0, segments: [],
                                 failure: "Cancelled")
        for result in [first, first, second, retry, failure] { try store.save(result) }
        let results = try store.results(clip)
        XCTAssertEqual(Set(results.map(\.id)), Set([first.id, second.id, retry.id, failure.id]))
        XCTAssertEqual(results.count, 4)
        XCTAssertEqual(first.speakerCount, 2)
        XCTAssertEqual(first.turnCount, 2)
        XCTAssertEqual(first.speed, 2, accuracy: 0.001)
        XCTAssertTrue(first.needsCoverageReview)
        XCTAssertTrue(first.markdown.contains("Labdien!"))
        XCTAssertEqual(try Data(contentsOf: store.wav(clip)), original)
    }

    func testMalformedAndInterruptedResults() throws {
        let clip = try store.importAudio(audio, source: "Fixture")
        let invalid = [
            Segment(start: 0, end: .nan, speaker: nil, text: "Bad"),
            Segment(start: -1, end: 1, speaker: nil, text: "Bad"),
            Segment(start: 0, end: 100, speaker: nil, text: "Bad"),
            Segment(start: 0, end: 1, speaker: nil, text: "Bad", confidence: 2),
            Segment(start: 1, end: 1, speaker: nil, text: "Bad")
        ]
        for segment in invalid {
            XCTAssertThrowsError(try store.save(Transcript(recording: clip, engine: "Test", version: "1",
                                                           elapsed: 1, segments: [segment])))
        }
        let stage = try store.stagingDirectory(in: store.directory(clip.id))
        try Data("{".utf8).write(to: stage.appendingPathComponent("transcript.json"))
        XCTAssertTrue(try store.results(clip).isEmpty)
        let complete = Transcript(recording: clip, engine: "Test", version: "1", elapsed: 1,
                                  segments: [Segment(start: 0, end: 1, speaker: "A", text: "Test")])
        try store.save(complete)
        let run = store.directory(clip.id).appendingPathComponent(complete.id.uuidString)
        try Data("{".utf8).write(to: run.appendingPathComponent("transcript.json"))
        XCTAssertThrowsError(try store.results(clip))
        XCTAssertThrowsError(try store.save(complete))
    }

    func testShortPublicationPassResumesAndStagesNewRunsOnce() async throws {
        let clip = try store.importAudio(audio, source: "User test")
        _ = try store.importAudio(audio, source: "Synthetic · skipped")
        let queue = PublicationQueue()
        try store.selectFolder(root)
        let expired = try await queue.stagePending(store, until: .distantPast)
        XCTAssertEqual(expired.staged, 0)
        XCTAssertFalse(expired.complete)
        let first = try await queue.stagePending(store, until: .distantFuture)
        XCTAssertEqual(first.staged, 1)
        XCTAssertTrue(first.complete)
        let repeated = try await queue.stagePending(store, until: .distantFuture)
        XCTAssertEqual(repeated.staged, 0)
        let run = Transcript(recording: clip, engine: "Fixture", version: "1", elapsed: 1,
                             segments: [Segment(start: 0, end: 1, speaker: "A", text: "Test")])
        try store.save(run)
        let next = try await queue.stagePending(store, until: .distantFuture)
        XCTAssertEqual(next.staged, 1)
        let runFolder = root.appendingPathComponent("Omi Recordings")
            .appendingPathComponent(try store.relativePath(clip)).appendingPathComponent(run.id.uuidString)
        let file = runFolder.appendingPathComponent("transcript.md")
        try files.removeItem(at: file)
        let repaired = try await queue.stagePending(store, until: .distantFuture)
        XCTAssertEqual(repaired.staged, 1)
        XCTAssertTrue(files.fileExists(atPath: file.path))
        try store.stopPublishing()
        let paused = try await queue.stagePending(store, until: .distantFuture)
        XCTAssertEqual(paused.staged, 0)
    }

    func testMacPublishesOnlyMissingRunsAndPhoneVerifiesSourceBeforeImport() throws {
        let clip = try store.importAudio(audio, source: "Fixture")
        try store.selectFolder(root)
        _ = try store.publish(clip)
        let folder = root.appendingPathComponent("Omi Recordings")
        let job = try XCTUnwrap(store.remoteJobs(in: folder).first)
        XCTAssertEqual(job.clip, clip)
        let run = Transcript(recording: clip, engine: "Mac", version: "1", elapsed: 1,
                             segments: [Segment(start: 0, end: 1, speaker: nil, text: "Ready")])
        try store.publishRemote(run, for: clip, in: job.folder)
        XCTAssertTrue(try store.remoteJobs(in: folder).isEmpty)
        let exported = job.folder.appendingPathComponent("audio.wav")
        let original = try Data(contentsOf: exported)
        try Data([1]).write(to: exported)
        XCTAssertThrowsError(try store.importRemoteRuns(clip, from: job.folder))
        XCTAssertTrue(try store.results(clip).isEmpty)
        try original.write(to: exported)
        XCTAssertEqual(try store.importRemoteRuns(clip, from: job.folder), 1)
        XCTAssertEqual(try store.importRemoteRuns(clip, from: job.folder), 0)
        XCTAssertEqual(try store.results(clip), [run])
    }

    func testPhonePullsCompletedMacRunWithoutBlockingPublication() async throws {
        let clip = try store.importAudio(audio, source: "Fixture")
        try store.selectFolder(root)
        _ = try store.publish(clip)
        let job = try XCTUnwrap(store.remoteJobs(in: root.appendingPathComponent("Omi Recordings")).first)
        let run = Transcript(recording: clip, engine: "Mac", version: "1", elapsed: 1,
                             segments: [Segment(start: 0, end: 1, speaker: nil, text: "Mac ready")])
        try store.publishRemote(run, for: clip, in: job.folder)

        let queue = PublicationQueue()
        let imported = try await queue.pullRemoteRuns(store, recordings: [clip], limit: 1)
        XCTAssertEqual(imported, 1)
        XCTAssertEqual(try store.results(clip), [run])
        let repeated = try await queue.pullRemoteRuns(store, recordings: [clip], limit: 1)
        XCTAssertEqual(repeated, 0)
    }

    func testAutomaticCopiesResumeAndStop() async throws {
        let clip = try store.importAudio(audio, source: "User test")
        let synthetic = try store.importAudio(audio, source: "Synthetic · solo")
        let queue = PublicationQueue()
        let disabled = try await queue.sync(store)
        XCTAssertTrue(disabled.isEmpty)
        try store.selectFolder(root)
        let reopened = try RecordingStore(root: store.root)
        let states = try await queue.sync(reopened)
        XCTAssertEqual(states[clip.id], .unverified)
        XCTAssertNil(states[synthetic.id])
        let target = root.appendingPathComponent("Omi Recordings").appendingPathComponent(try store.relativePath(clip))
        XCTAssertTrue(files.fileExists(atPath: target.appendingPathComponent("audio.wav").path))
        let run = Transcript(recording: clip, engine: "Fixture", version: "1", elapsed: 1,
                             segments: [Segment(start: 0, end: 1, speaker: "A", text: "Test")])
        try store.save(run)
        _ = try await queue.sync(reopened, only: clip.id)
        XCTAssertTrue(files.fileExists(atPath: target.appendingPathComponent(run.id.uuidString + "/transcript.md").path))
        try store.stopPublishing()
        let stopped = try await queue.sync(reopened)
        XCTAssertTrue(stopped.isEmpty)
    }

    func testInterruptedHandoffAndPublicationRetry() throws {
        let clip = try store.importAudio(audio, source: "Fixture")
        XCTAssertThrowsError(try store.publish(clip))
        try store.selectFolder(root)
        let reopened = try RecordingStore(root: store.root)
        let path = try reopened.relativePath(clip)
        XCTAssertEqual(path.split(separator: "/").count, 2)
        XCTAssertTrue(path.hasSuffix(clip.id.uuidString))
        let destination = root.appendingPathComponent("Omi Recordings").appendingPathComponent(path)
        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        try Data([1]).write(to: destination.appendingPathComponent(".interrupted.partial"))
        XCTAssertEqual(try reopened.status(clip), .pending)
        XCTAssertEqual(try reopened.publish(clip), .unverified)
        let result = Transcript(recording: clip, engine: "Test", version: "1", elapsed: 1,
                                segments: [Segment(start: 0, end: 1, speaker: "A", text: "Test")])
        try reopened.save(result)
        XCTAssertEqual(try reopened.status(clip), .pending)
        XCTAssertEqual(try reopened.publish(clip), .unverified)
        let run = destination.appendingPathComponent(result.id.uuidString)
        let json = try Data(contentsOf: run.appendingPathComponent("transcript.json"))
        XCTAssertEqual(try JSONDecoder().decode(Transcript.self, from: json), result)
        let published = destination.appendingPathComponent("audio.wav")
        XCTAssertEqual(try Data(contentsOf: published), try Data(contentsOf: store.wav(clip)))
        try Data([2]).write(to: published)
        XCTAssertThrowsError(try reopened.publish(clip))
        XCTAssertEqual(try Data(contentsOf: published), Data([2]))
    }
}
