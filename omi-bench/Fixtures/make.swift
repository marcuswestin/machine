import AVFoundation

// Synthetic voices only. Run from a temporary directory with the two AIFF files.
func read(_ name: String) throws -> [Float] {
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: name + ".aiff"))
    precondition(file.processingFormat.sampleRate == 22050 && file.processingFormat.channelCount == 1)
    let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: UInt32(file.length))!
    try file.read(into: buffer)
    return Array(UnsafeBufferPointer(start: buffer.floatChannelData![0], count: Int(buffer.frameLength)))
}

func write(_ name: String, _ samples: [Float]) throws {
    let format = AVAudioFormat(standardFormatWithSampleRate: 22050, channels: 1)!
    let file = try AVAudioFile(forWriting: URL(fileURLWithPath: name + ".wav"),
                                settings: [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 22050,
                                           AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16])
    let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: UInt32(samples.count))!
    buffer.frameLength = UInt32(samples.count)
    samples.withUnsafeBufferPointer { buffer.floatChannelData![0].update(from: $0.baseAddress!, count: $0.count) }
    try file.write(from: buffer)
    file.close()
}

let a = try read("english")
let b = try read("swedish")
let pause = [Float](repeating: 0, count: 11025)
try write("solo", a)
try write("mixed", a + pause + b + pause + a)
let offset = a.count / 2
var overlap = [Float](repeating: 0, count: max(a.count, offset + b.count))
for i in a.indices { overlap[i] += a[i] * 0.5 }
for i in b.indices { overlap[offset + i] += b[i] * 0.5 }
try write("overlap", overlap)
