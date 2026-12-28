import AVFoundation
import XCTest
@testable import BenchCore

final class RestoreTests: XCTestCase {
    private let files = FileManager.default
    private let queue = PublicationQueue()
    private var root: URL!
    private var original: RecordingStore!
    private var local: RecordingStore!
    private var drive: URL { root.appendingPathComponent("Omi Recordings") }

    override func setUpWithError() throws {
        root = files.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        original = try RecordingStore(root: root.appendingPathComponent("original"))
        local = try RecordingStore(root: root.appendingPathComponent("local"))
        try original.selectFolder(root)
        try local.selectFolder(drive)
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: root)
    }

    private func publish() throws -> Recording {
        let file = root.appendingPathComponent("sample.wav")
        let format = try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 48_000, channels: 2))
        var settings = format.settings
        settings[AVLinearPCMIsNonInterleaved] = false
        let writer = try AVAudioFile(forWriting: file, settings: settings)
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 48_000))
        pcm.frameLength = 48_000
        for channel in 0..<2 {
            let samples = try XCTUnwrap(pcm.floatChannelData?[channel])
            for frame in 0..<48_000 { samples[frame] = Float(frame % 120) / 240 - 0.25 }
        }
        try writer.write(from: pcm)
        writer.close()
        let clip = try original.importAudio(file, source: "sample.wav", metadata: Data(#"{"sequence":7}"#.utf8))
        try Data("2020-03-20/16-05-04".utf8).write(to: original.directory(clip.id).appendingPathComponent(".export-date"))
        let run = Transcript(recording: clip, engine: "Test", version: "1", elapsed: 1,
                             segments: [Segment(start: 0, end: 1, speaker: nil, text: "Test")])
        try original.save(run)
        _ = try original.publish(clip)
        return clip
    }

    private func publishPendant() throws -> Recording {
        let spool = try Spool(root.appendingPathComponent("spool"))
        var info = Data([2])
        info.put(UInt64(9))
        info.put(UInt64(15))
        info.put(UInt32(100))
        info.put(UInt64(0))
        info.put(UInt16(444))
        info.append(contentsOf: [15, 1])
        info.put(UInt64(42))
        var bytes = Data()
        bytes.put(UInt32(1_700_000_000))
        bytes.append(contentsOf: [3, 0xb8, 0xff, 0xfe])
        bytes.append(Data(repeating: 0, count: 444 - bytes.count))
        let id = UUID()
        let device = UUID()
        for start in 9...10 {
            _ = try spool.save(bytes, device: device, info: RingInfo(info), start: UInt64(start), session: id)
        }
        let audio = try XCTUnwrap(spool.render(id))
        let clip = try original.importAudio(audio, source: "Omi pendant", rawDirectory: spool.raw(id), id: id)
        _ = try original.publish(clip)
        return clip
    }

    private func backup(_ clip: Recording) throws -> URL {
        drive.appendingPathComponent(try original.relativePath(clip))
    }

    private func expectFailure() async {
        do {
            _ = try await queue.restore(local)
            XCTFail("Invalid backup was accepted")
        } catch {}
    }

    func testDownloadRetryCountsPartialCommitsOnce() async throws {
        var attempts = 0
        let count = try await queue.restoreBatch { restored in
            attempts += 1
            if attempts == 1 {
                restored += 1
                throw StoreError.driveOffline
            }
            restored += 2
        }
        XCTAssertEqual(attempts, 2)
        XCTAssertEqual(count, 3)
    }

    func testDownloadRetryIsBoundedAndOnlyForUnavailableDrive() async throws {
        var attempts = 0
        do {
            _ = try await queue.restoreBatch { _ in
                attempts += 1
                throw StoreError.driveOffline
            }
            XCTFail("Unavailable backup should fail after retries")
        } catch StoreError.driveOffline {}
        XCTAssertEqual(attempts, 4)
        do {
            _ = try await queue.restoreBatch { _ in
                attempts += 1
                throw StoreError.invalidAudio
            }
            XCTFail("Corrupt audio should fail immediately")
        } catch StoreError.invalidAudio {}
        XCTAssertEqual(attempts, 5)
    }

    func testCancellationStopsDownloadRetry() async throws {
        let task = Task {
            try await queue.restoreBatch { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                throw StoreError.driveOffline
            }
        }
        do {
            _ = try await task.value
            XCTFail("Cancelled restore should stop")
        } catch is CancellationError {}
    }

    func testLegacyExportRestoresOnlySourceFilesAndPreservesPathOnRestart() async throws {
        let clip = try publish()
        let copy = try backup(clip)
        let names = try files.contentsOfDirectory(atPath: copy.path).sorted()
        XCTAssertFalse(names.contains(".export-date"))
        let restored = try await queue.restore(local)
        XCTAssertEqual(restored, 1)
        XCTAssertEqual(try local.recordings(), [clip])
        XCTAssertEqual(try local.relativePath(clip), try original.relativePath(clip))
        let folder = local.directory(clip.id)
        let sources = ["metadata.json", "original.wav", "audio.wav", "source.json"]
        XCTAssertEqual(try files.contentsOfDirectory(atPath: folder.path).sorted(), (sources + [".export-date"]).sorted())
        for name in sources {
            XCTAssertEqual(try Data(contentsOf: folder.appendingPathComponent(name)),
                           try Data(contentsOf: copy.appendingPathComponent(name)))
        }
        XCTAssertEqual(try files.contentsOfDirectory(atPath: copy.path).sorted(), names)
        let reopened = try RecordingStore(root: local.root)
        let repeated = try await queue.restore(reopened)
        XCTAssertEqual(repeated, 0)
        XCTAssertEqual(try reopened.recordings(), [clip])
    }

    func testRawReceiptDamageAndInterruptedExportsAllowRetry() async throws {
        let clip = try publishPendant()
        let other = try publish()
        let raw = try backup(clip).appendingPathComponent("raw")
        let payload = raw.appendingPathComponent("00000000000000000001/packets.bin")
        let valid = try Data(contentsOf: payload)
        var damaged = valid
        damaged[3] ^= 1
        try damaged.write(to: payload)
        await expectFailure()
        XCTAssertEqual(try local.recordings(), [other])
        XCTAssertEqual(try Data(contentsOf: payload), damaged)
        try valid.write(to: payload)
        let retry = try await queue.restore(local)
        XCTAssertEqual(retry, 1)
        let item = try Conversation.read(clip, store: local)
        XCTAssertEqual(item.date, Date(timeIntervalSince1970: 1_700_000_000))
        let spans = try Timeline.load([item], store: local)
        XCTAssertEqual(spans.first?.position?.next, 11)
        XCTAssertEqual(spans.first?.source.end, clip.duration)
    }

    func testIncompleteAndConflictingCopiesNeverCommit() async throws {
        let clip = try publish()
        let folder = try backup(clip)
        let wav = folder.appendingPathComponent("audio.wav")
        let bytes = try Data(contentsOf: wav)
        try files.removeItem(at: wav)
        await expectFailure()
        try Data(bytes.dropLast()).write(to: wav)
        await expectFailure()
        try bytes.write(to: wav)
        let duplicate = folder.deletingLastPathComponent().appendingPathComponent("12-00-00 · \(clip.id)")
        try files.copyItem(at: folder, to: duplicate)
        await expectFailure()
        XCTAssertTrue(try local.recordings().isEmpty)
        try files.removeItem(at: duplicate)
        let count = try await queue.restore(local)
        XCTAssertEqual(count, 1)
    }

    func testHiddenPlaceholderAndSymlinkCannotSubstituteForOriginal() async throws {
        let clip = try publish()
        let folder = try backup(clip)
        let source = folder.appendingPathComponent("original.wav")
        let placeholder = folder.appendingPathComponent(".original.wav.icloud")
        try files.moveItem(at: source, to: placeholder)
        await expectFailure()
        XCTAssertTrue(try local.recordings().isEmpty)
        try files.moveItem(at: placeholder, to: source)
        let saved = root.appendingPathComponent("saved.wav")
        try files.moveItem(at: source, to: saved)
        try files.createSymbolicLink(at: source, withDestinationURL: saved)
        await expectFailure()
        XCTAssertTrue(try local.recordings().isEmpty)
        try files.removeItem(at: source)
        try files.moveItem(at: saved, to: source)
        let count = try await queue.restore(local)
        XCTAssertEqual(count, 1)
    }
}
