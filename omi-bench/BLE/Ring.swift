// BasedHardware/omi @ 91c8597a47ad3fd9087162ffb226ff19647c6578 (MIT).
// See PENDANT_RING_CUSTODY.md, ring_protocol.dart, storage.c and transport.c.
import Foundation
import Copus

enum RingError: LocalizedError {
    case unsupported, incomplete, changed, unverified, pressure, lost(Int), rejected(UInt8)

    var errorDescription: String? {
        switch self {
        case .unsupported: "Requires Omi Opus 320 and custody v1 with ring ID, explicit reclaim and live persistence."
        case .incomplete: "Incomplete or malformed transfer. Reconnect and retry."
        case .changed: "Pendant ring or available range changed. Check storage and retry."
        case .unverified: "Test could not verify matching live and stored packets. Try again."
        case .pressure: "Phone storage is low. Free up space before transferring."
        case .lost(let count): "Live packet gap of \(count). Use a verified ring transfer to recover audio."
        case .rejected(let status): "Pendant rejected command (\(status)). Reconnect and retry."
        }
    }
}

extension Data {
    func number<T: FixedWidthInteger>(at offset: Int, as: T.Type = T.self) -> T {
        withUnsafeBytes { T(bigEndian: $0.loadUnaligned(fromByteOffset: offset, as: T.self)) }
    }

    mutating func put<T: FixedWidthInteger>(_ value: T) {
        append(contentsOf: Swift.withUnsafeBytes(of: value.bigEndian) { Array($0) })
    }
}

// The pinned button.c sends two little-endian words for a gesture and
// appends a four-byte marker for a double tap.
struct PendantButtonEvent {
    static func isSingleTap(_ data: Data) -> Bool {
        data.elementsEqual([1, 0, 0, 0, 0, 0, 0, 0])
    }

    static func isHoldRelease(_ data: Data) -> Bool {
        data.elementsEqual([5, 0, 0, 0, 0, 0, 0, 0])
    }

    static func isDoubleTap(_ data: Data) -> Bool {
        data.count == 12 && data.prefix(8).elementsEqual([2, 0, 0, 0, 0, 0, 0, 0])
    }
}

struct PendantPulsePattern: Equatable {
    static let durationModeKey = "pendant.stageBuzzByDuration"
    enum Kind { case stage, microphone, reconnect }
    let kind: Kind
    // The Omi motor accepts one byte per pulse, with fixed durations.
    let command: UInt8
    let duration: Int
    let count: Int
    let initialDelay: Int
    // The motor can start as late as the acknowledgment. Reserve the entire pulse and gap from there.
    let intervalAfterAck: Int

    private init(_ kind: Kind, command: UInt8, duration: Int, count: Int, gap: Int, initialDelay: Int) {
        self.kind = kind
        self.command = command
        self.duration = duration
        self.count = count
        self.initialDelay = initialDelay
        intervalAfterAck = duration + gap
    }

    static func stage(_ number: Int, byDuration: Bool) -> Self {
        if byDuration {
            if number == 4 {
                return Self(.stage, command: 3, duration: 500, count: 2, gap: 100, initialDelay: 100)
            }
            // Firmware commands 1, 2 and 3 produce 100, 300 and 500 ms respectively.
            return Self(.stage, command: UInt8(number), duration: 100 + (number - 1) * 200,
                        count: 1, gap: 0, initialDelay: 100)
        }
        return Self(.stage, command: 1, duration: 100, count: number, gap: 50, initialDelay: 100)
    }
    static let mute = Self(.microphone, command: 3, duration: 500, count: 1, gap: 0, initialDelay: 0)
    static let unmute = Self(.microphone, command: 2, duration: 300, count: 2, gap: 100, initialDelay: 0)
    static let reconnect = Self(.reconnect, command: 3, duration: 500, count: 3, gap: 250, initialDelay: 0)
}

struct PendantMuteFeedback {
    private var lastConfirmed: Bool?

    mutating func confirm(_ muted: Bool?) -> PendantPulsePattern? {
        guard let muted else { return nil }
        let previous = lastConfirmed
        lastConfirmed = muted
        guard let previous, previous != muted else { return nil }
        return muted ? .mute : .unmute
    }
}

struct RingInfo: Codable, Equatable {
    static let bytes = 444
    let read, write, dropped, ring: UInt64
    let capacity: UInt32
    let caps: UInt8

    init(_ data: Data) throws {
        guard data.count == 41, data.first == 2, data.number(at: 29, as: UInt16.self) == Self.bytes,
              data[data.startIndex + 32] == 1 else { throw RingError.unsupported }
        caps = data[data.startIndex + 31]
        guard caps & 0x0b == 0x0b else { throw RingError.unsupported }
        read = data.number(at: 1)
        write = data.number(at: 9)
        capacity = data.number(at: 17)
        dropped = data.number(at: 21)
        ring = data.number(at: 33)
        guard ring != 0, capacity > 0, write >= read, write - read <= capacity else {
            throw RingError.incomplete
        }
    }

    var usage: String {
        let percent = 100 * (write - read) / UInt64(capacity)
        return "\(percent)% full · \(write - read) of \(capacity) records · \(dropped) dropped"
    }

    var hasRoomForTest: Bool {
        // Even at one record per frame, a 30-second test at 50 fps needs at most
        // 1,500 records, plus a partially packed record at each boundary.
        let unread = write - read
        return unread < UInt64(capacity) * 8 / 10 && UInt64(capacity) - unread >= 1502
    }

    func advance(to end: UInt64) throws -> Data {
        guard end > read, end <= write else { throw RingError.changed }
        var data = Data([0x15])
        data.put(ring)
        data.put(end)
        return data
    }
}

/// A pass can span several clips, but never follows the writer past the
/// snapshot that started it. A request can span several firmware windows.
struct AutomaticPass {
    static let windowsPerClip = 12
    let windows: Int
    let deadline: Date
    let limit: UInt64

    init(now: Date, foreground: Bool, scheduledUntil: Date?, next: UInt64, write: UInt64,
         through head: UInt64? = nil) {
        if let scheduledUntil {
            // Reserve time for the last window's verification and commit.
            windows = scheduledUntil.timeIntervalSince(now) > 30 ? 120 : 24
            deadline = scheduledUntil.addingTimeInterval(-2)
        } else {
            windows = foreground ? Self.windowsPerClip : 2
            deadline = now.addingTimeInterval(foreground ? 20 : 6)
        }
        let end = min(write, head ?? write)
        let available = end - min(next, end)
        limit = next + min(available, RingRead.window * UInt64(windows))
    }

    static func retryDelay(backlog: UInt64, madeProgress: Bool) -> TimeInterval {
        guard backlog > 0 else { return 60 }
        // Yield to rendering and publication, then resume a sustained backlog.
        return madeProgress && backlog >= RingRead.window * UInt64(windowsPerClip) ? 1.5 : 15
    }
}

struct ReleaseSchedule {
    static func shouldPlan(now: Date, nextCheck: Date, read: UInt64, write: UInt64, cursor: UInt64,
                           remainingWindows: Int, deadline: Date, foreground: Bool, handoff: Bool) -> Bool {
        // Opt-in skips the record being written, even on an empty ring.
        guard !handoff, read < min(cursor, write), remainingWindows > 0,
              now >= nextCheck, now < deadline else { return false }
        if cursor >= write { return true }
        // Reserve two sequential windows, one recent sample and one missing history window.
        return foreground && remainingWindows >= 4
    }
}

struct RingRead {
    // One firmware SD batch. The firmware treats count zero as an unbounded read.
    static let window: UInt64 = 36

    // CoreBluetooth can deliver transfer notifications during discovery, before
    // this connection has issued any READ. Never feed those bytes to a future read.
    static func unsolicited(_ opcode: UInt8?, busy: Bool, idle: Bool) -> Bool {
        guard !busy else { return false }
        switch opcode {
        case 3, 4, 5, 6: return true
        case 1, 2: return idle
        default: return false
        }
    }

    let start, end: UInt64
    private var begun = false
    private var bytes = Data()
    var received: Int { bytes.count }

    // Fixed labels only. Never include the source bytes or sequence numbers.
    func framingIssue(_ data: Data) -> String? {
        let expected = Int(end - start) * RingInfo.bytes
        switch data.first {
        case 5:
            if begun { return "duplicateBegin" }
            if data.count != 13 { return "beginLength" }
            if data.number(at: 1, as: UInt64.self) != start { return "beginStart" }
            if data.number(at: 9, as: UInt32.self) != end - start { return "beginCount" }
        case 3:
            if !begun { return "dataBeforeBegin" }
            if data.count <= 1 { return "emptyData" }
            if data.count - 1 > expected - bytes.count { return "excessData" }
        case 4:
            if !begun { return "doneBeforeBegin" }
            if data.count != 10 { return "doneLength" }
            if data[data.startIndex + 1] != 0 { return "doneStatus" }
            if data.number(at: 2, as: UInt64.self) != end { return "doneEnd" }
            if bytes.count != expected { return "shortData" }
        default: return "unexpectedOpcode"
        }
        return nil
    }

    init(start: UInt64, end: UInt64) throws {
        try self.init(start: start, end: end, maximum: Self.window)
    }

    // The firmware reads 36 records from SD at a time, but a single READ
    // can span several SD batches. Keep stored receipts at their original size.
    static func batch(start: UInt64, end: UInt64) throws -> RingRead {
        try RingRead(start: start, end: end, maximum: window * UInt64(AutomaticPass.windowsPerClip))
    }

    private init(start: UInt64, end: UInt64, maximum: UInt64) throws {
        guard end > start, end - start <= maximum else { throw RingError.changed }
        self.start = start
        self.end = end
    }

    var windowCount: Int { Int((end - start + Self.window - 1) / Self.window) }

    var command: Data {
        var data = Data([0x11])
        data.put(start)
        data.put(UInt32(end - start))
        return data
    }

    mutating func receive(_ data: Data) throws -> Data? {
        guard framingIssue(data) == nil else { throw RingError.incomplete }
        switch data.first {
        case 5:
            begun = true
        case 3:
            bytes.append(data.dropFirst())
        case 4:
            return bytes
        default: throw RingError.incomplete
        }
        return nil
    }
}

/// A restored subscription can deliver queued packets from an earlier transfer.
/// Their origin is unknown. Wait for a quiet link before issuing a new READ.
struct CompetingTraffic {
    private var last: TimeInterval?
    private var quietUntil: TimeInterval = 0

    mutating func observe(at time: TimeInterval) {
        if let last, time - last <= 5 || time < quietUntil { quietUntil = time + 15 }
        last = time
    }

    func busy(at time: TimeInterval) -> Bool { time < quietUntil }

    func remainingQuietTime(at time: TimeInterval) -> TimeInterval { max(0, quietUntil - time) }

    func quiet(at time: TimeInterval) -> Bool {
        guard let last else { return true }
        return time - last >= 15
    }
}

struct RingRecords {
    let timestamps: [UInt32]
    let counts: [Int]
    let packets: [Data]

    func validateDecoding() throws {
        var status: Int32 = 0
        guard let decoder = opus_decoder_create(16_000, 1, &status) else { throw RingError.incomplete }
        defer { opus_decoder_destroy(decoder) }
        var samples = [Int16](repeating: 0, count: 320)
        for packet in packets {
            let count = packet.withUnsafeBytes { bytes in
                opus_decode(decoder, bytes.bindMemory(to: UInt8.self).baseAddress,
                            Int32(packet.count), &samples, 320, 0)
            }
            guard count == 320 else { throw RingError.incomplete }
        }
    }

    init(_ data: Data) throws {
        guard !data.isEmpty, data.count.isMultiple(of: RingInfo.bytes) else { throw RingError.incomplete }
        var times = [UInt32]()
        var frames = [Data]()
        var lengths = [Int]()
        let bytes = Array(data)
        for start in stride(from: 0, to: data.count, by: RingInfo.bytes) {
            // Preserve the high-bit uptime flag separately from phone wall time.
            times.append(data.number(at: start))
            let end = start + RingInfo.bytes
            var offset = start + 4
            let before = frames.count
            while offset < end {
                let count = Int(bytes[offset])
                offset += 1
                guard count > 0 else { continue }
                guard offset + count <= end else { throw RingError.incomplete }
                let packet = Data(bytes[offset ..< offset + count])
                try validateOpus(packet)
                frames.append(packet)
                offset += count
            }
            lengths.append(frames.count - before)
        }
        timestamps = times
        counts = lengths
        packets = frames
    }
}

// Firmware codec 21 sends mono CELT, one 20 ms frame per packet, at most 160 bytes.
func validateOpus(_ packet: Data) throws {
    guard let toc = packet.first, packet.count >= 2, packet.count <= 160,
          toc >= 128, toc & 31 == 24 else { throw RingError.incomplete }
}

struct LivePackets {
    private(set) var packets = [Data]()
    private(set) var gaps = 0
    private var expected: UInt16?
    private var partial = Data()
    private var fragment = 0

    mutating func receive(_ data: Data) throws {
        guard data.count > 3, data.count <= 163 else { throw RingError.incomplete }
        let id = UInt16(bigEndian: data.number(at: 0))
        let part = Int(data[data.startIndex + 2])
        if let expected, id != expected {
            gaps += Int(id &- expected)
            throw RingError.lost(gaps)
        }
        expected = id &+ 1
        if part == 0 {
            try finish()
            fragment = 0
        }
        guard part == fragment else { throw RingError.incomplete }
        partial.append(data.dropFirst(3))
        guard partial.count <= 160 else { throw RingError.incomplete }
        fragment += 1
    }

    mutating func finish() throws {
        guard !partial.isEmpty else { return }
        try validateOpus(partial)
        packets.append(partial)
        partial = Data()
    }

    mutating func takePackets() -> [Data] {
        let result = packets
        packets = []
        return result
    }

    func verifies(_ stored: [Data]) -> Bool {
        guard !stored.isEmpty, stored.count <= packets.count, gaps == 0 else { return false }
        return (0 ... packets.count - stored.count).contains { start in
            packets[start ..< start + stored.count].elementsEqual(stored)
        }
    }
}
