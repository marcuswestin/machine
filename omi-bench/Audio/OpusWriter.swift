import AVFoundation
import Copus

/// One stateful decoder per contiguous sequence. Never treat corrupt bytes as silence.
final class OpusWriter {
    private let decoder: OpaquePointer
    private let output: AVAudioFile
    private let buffer: AVAudioPCMBuffer

    init(url: URL) throws {
        guard let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                         channels: 1, interleaved: true),
              // Opus allows up to 120 ms of audio per packet.
              let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1920)
        else { throw StoreError.invalidAudio }
        self.buffer = buffer
        output = try AVAudioFile(forWriting: url, settings: format.settings,
                                 commonFormat: .pcmFormatInt16, interleaved: true)
        var status: Int32 = 0
        guard let decoder = opus_decoder_create(16_000, 1, &status) else { throw StoreError.invalidAudio }
        self.decoder = decoder
    }

    deinit { opus_decoder_destroy(decoder) }

    func append(_ packet: Data) throws {
        guard !packet.isEmpty, packet.count <= 1275, let samples = buffer.int16ChannelData?[0]
        else { throw StoreError.invalidAudio }
        let frames = packet.withUnsafeBytes { bytes in
            opus_decode(decoder, bytes.bindMemory(to: UInt8.self).baseAddress,
                        Int32(packet.count), samples, Int32(buffer.frameCapacity), 0)
        }
        guard frames > 0 else { throw StoreError.invalidAudio }
        buffer.frameLength = UInt32(frames)
        try output.write(from: buffer)
    }

    func finish() throws {
        guard output.framePosition > 0 else { throw StoreError.invalidAudio }
        output.close()
    }
}
