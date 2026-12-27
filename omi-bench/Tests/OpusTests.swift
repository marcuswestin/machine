import XCTest
import Copus
import AVFoundation
@testable import BenchCore

final class OpusTests: XCTestCase {
    func testDisposableToneRoundTrip() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        let store = try RecordingStore(root: root)
        defer { try? FileManager.default.removeItem(at: root) }
        let url = root.appendingPathComponent("tone.wav")
        let writer = try OpusWriter(url: url)
        var error: Int32 = 0
        let encoder = try XCTUnwrap(opus_encoder_create(16_000, 1, OPUS_APPLICATION_VOIP, &error))
        defer { opus_encoder_destroy(encoder) }
        let samples = (0..<320).map { Int16(4000 * sin(Double($0) * .pi / 20)) }
        var bytes = [UInt8](repeating: 0, count: 512)
        for _ in 0..<50 {
            let count = opus_encode(encoder, samples, 320, &bytes, 512)
            XCTAssertGreaterThan(count, 0)
            try writer.append(Data(bytes.prefix(Int(count))))
        }
        XCTAssertThrowsError(try writer.append(Data()))
        try writer.finish()
        let clip = try store.importAudio(url, source: "Disposable tone")
        XCTAssertEqual(clip.duration, 1, accuracy: 0.001)
        let audio = try AVAudioFile(forReading: store.wav(clip))
        let pcm = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: 16000))
        try audio.read(into: pcm)
        XCTAssertTrue((0..<Int(pcm.frameLength)).contains { abs(pcm.floatChannelData![0][$0]) > 0.01 })
    }
}
