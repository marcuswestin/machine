import AVFoundation

// Limit working memory to a few buffers even for long conversations.
func normalizeAudio(from source: URL, to destination: URL) throws -> Double {
    let input = try AVAudioFile(forReading: source)
    defer { input.close() }
    guard input.length > 0,
          let format = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 16_000,
                                     channels: 1, interleaved: true),
          let converter = AVAudioConverter(from: input.processingFormat, to: format),
          let outputBuffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 16_384),
          let inputBuffer = AVAudioPCMBuffer(pcmFormat: input.processingFormat, frameCapacity: 16_384)
    else { throw StoreError.invalidAudio }

    let output = try AVAudioFile(forWriting: destination, settings: format.settings,
                                 commonFormat: .pcmFormatInt16, interleaved: true)
    var frames: AVAudioFramePosition = 0
    var readError: Error?
    while true {
        var conversionError: NSError?
        let status = converter.convert(to: outputBuffer, error: &conversionError) { count, state in
            do {
                let remaining = input.length - input.framePosition
                if remaining > 0 {
                    let frames = min(count, inputBuffer.frameCapacity, AVAudioFrameCount(clamping: remaining))
                    try input.read(into: inputBuffer, frameCount: frames)
                    guard inputBuffer.frameLength > 0 else { throw StoreError.invalidAudio }
                    state.pointee = .haveData
                    return inputBuffer
                }
            } catch { readError = error }
            state.pointee = .endOfStream
            return nil
        }
        if let readError { throw readError }
        if let conversionError { throw conversionError }
        if outputBuffer.frameLength > 0 {
            try output.write(from: outputBuffer)
            frames += AVAudioFramePosition(outputBuffer.frameLength)
        }
        if status == .endOfStream { break }
        guard status == .haveData, outputBuffer.frameLength > 0 else { throw StoreError.invalidAudio }
    }
    output.close()
    let verified = try AVAudioFile(forReading: destination)
    guard frames > 0, verified.length == frames, verified.fileFormat.sampleRate == 16_000,
          verified.fileFormat.channelCount == 1, verified.fileFormat.commonFormat == .pcmFormatInt16
    else { throw StoreError.invalidAudio }
    return Double(frames) / 16_000
}
