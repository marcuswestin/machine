import Foundation
import Copus

enum ActionCaptureError: LocalizedError {
    case muted, unavailable, timeout, noAudio
    var errorDescription: String? {
        switch self {
        case .muted: "The pendant microphone is muted."
        case .unavailable: "The pendant is unavailable for live capture."
        case .timeout: "The pendant took too long to return the audio."
        case .noAudio: "No audio was available around the tap."
        }
    }
}

// Action reads are independent of custody and never advance the import cursor.
struct ActionCapture {
    let marker: PendantBookmark
    var confirmed = false
    private(set) var first: UInt64?
    private(set) var next: UInt64?
    private(set) var bytes = Data()
    private var headTime: Date?
    private(set) var anchor = 0.0
    private(set) var duration = 0.0
    private(set) var trailingQuiet = 0.0

    init(marker: PendantBookmark) { self.marker = marker }

    mutating func read(_ info: RingInfo, at now: Date) throws -> RingRead? {
        guard marker.ring == nil || marker.ring == info.ring else { throw RingError.changed }
        if headTime == nil { headTime = now }
        let start = next ?? max(info.read, info.write - min(info.write, 144))
        guard start >= info.read, start <= info.write else { throw RingError.changed }
        guard start < info.write else { return nil }
        return try RingRead.batch(start: start, end: min(info.write, start + 144))
    }

    mutating func append(_ data: Data, range: RingRead, info: RingInfo) throws {
        guard let headTime, marker.ring == nil || marker.ring == info.ring,
              range.start >= info.read, range.end <= info.write,
              next == nil || next == range.start,
              data.count == Int(range.end - range.start) * RingInfo.bytes else { throw RingError.changed }
        let records = try RingRecords(data)
        let length = Double(records.packets.count) / 50
        if first == nil {
            first = range.start
            anchor = max(0, length - headTime.timeIntervalSince(marker.date))
        }
        bytes.append(data)
        next = range.end
        duration += length
        trailingQuiet = try quietTail(records.packets, previous: trailingQuiet)
    }

    // Only the last half-second is needed to decide whether to ask for
    // more audio. Keep full decoding and inference off the Bluetooth queue.
    private func quietTail(_ frames: [Data], previous: Double) throws -> Double {
        var code: Int32 = 0
        guard let decoder = opus_decoder_create(16_000, 1, &code) else { throw RingError.incomplete }
        defer { opus_decoder_destroy(decoder) }
        var samples = [Int16](repeating: 0, count: 320)
        var quiet = frames.count > 30 ? 0 : previous
        for frame in frames.suffix(30) {
            let count = frame.withUnsafeBytes { raw in
                opus_decode(decoder, raw.bindMemory(to: UInt8.self).baseAddress, Int32(frame.count), &samples, 320, 0)
            }
            guard count == 320 else { throw RingError.incomplete }
            let energy = samples.reduce(0.0) { $0 + Double($1) * Double($1) } / 320
            quiet = energy < 40_000 ? quiet + 0.02 : 0
        }
        return quiet
    }

    func render(to url: URL) throws {
        let records = try RingRecords(bytes)
        let writer = try OpusWriter(url: url)
        for packet in records.packets { try writer.append(packet) }
        try writer.finish()
    }
}
