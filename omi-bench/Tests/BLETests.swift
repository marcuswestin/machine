import AVFoundation
import XCTest
@testable import BenchCore

final class BLETests: XCTestCase {
    private let device = UUID()
    private let packet = Data([0xb8, 0xff, 0xfe])

    private func info(read: UInt64 = 9, write: UInt64 = 15, ring: UInt64 = 42,
                      caps: UInt8 = 15, dropped: UInt64 = 5) throws -> RingInfo {
        var bytes = Data([2])
        bytes.put(read)
        bytes.put(write)
        bytes.put(UInt32(100))
        bytes.put(dropped)
        bytes.put(UInt16(444))
        bytes.append(contentsOf: [caps, 1])
        bytes.put(ring)
        return try RingInfo(bytes)
    }

    private func record() -> Data {
        var result = Data()
        result.put(UInt32(0x80000003))
        result.append(UInt8(packet.count))
        result.append(packet)
        result.append(Data(repeating: 0, count: 444 - result.count))
        return result
    }

    private func spool() throws -> Spool {
        let root = FileManager.default.temporaryDirectory.resolvingSymlinksInPath().appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return try Spool(root)
    }

    func testCapabilitiesAndScopedCommands() throws {
        let ring = try info()
        XCTAssertEqual(ring.read, 9)
        XCTAssertEqual(ring.dropped, 5)
        XCTAssertThrowsError(try info(caps: 7))
        XCTAssertThrowsError(try info(caps: 10))
        XCTAssertThrowsError(try info(ring: 0))
        XCTAssertThrowsError(try info(read: 16))
        XCTAssertThrowsError(try RingInfo(Data(repeating: 0, count: 31)))
        XCTAssertThrowsError(try ring.advance(to: 16))
        XCTAssertThrowsError(try RingRead(start: 9, end: 9))
        XCTAssertThrowsError(try RingRead(start: 9, end: 46))
        XCTAssertEqual(try RingRead(start: 9, end: 10).command,
                       Data([0x11, 0, 0, 0, 0, 0, 0, 0, 9, 0, 0, 0, 1]))
        XCTAssertEqual(try ring.advance(to: 10),
                       Data([0x15, 0, 0, 0, 0, 0, 0, 0, 42, 0, 0, 0, 0, 0, 0, 0, 10]))
    }

    func testBoundedReadAndInterruptedTransfer() throws {
        var read = try RingRead(start: 9, end: 10)
        let begin = Data([5, 0, 0, 0, 0, 0, 0, 0, 9, 0, 0, 0, 1])
        let done = Data([4, 0, 0, 0, 0, 0, 0, 0, 0, 10])
        XCTAssertThrowsError(try read.receive(Data([3, 0])))
        XCTAssertNil(try read.receive(begin))
        XCTAssertThrowsError(try read.receive(begin))
        XCTAssertNil(try read.receive(Data([3]) + record().prefix(133)))
        XCTAssertThrowsError(try read.receive(done))
        XCTAssertThrowsError(try read.receive(Data([3]) + record()))
        XCTAssertNil(try read.receive(Data([3]) + record().dropFirst(133)))
        XCTAssertThrowsError(try read.receive(Data([4, 10]) + done.dropFirst(2)))
        XCTAssertEqual(try read.receive(done), record())
        let records = try RingRecords(record())
        XCTAssertEqual(records.timestamps, [0x80000003])
        XCTAssertEqual(records.packets, [packet])
        try records.validateDecoding()
        var malformed = record()
        malformed[443] = 3
        XCTAssertThrowsError(try RingRecords(malformed))
        var exact = Data(repeating: 0, count: 440)
        exact.append(3)
        exact.append(packet)
        XCTAssertEqual(try RingRecords(exact).packets, [packet])
    }

    func testUnsolicitedControlNotificationsNeverEnterARead() throws {
        for opcode: UInt8 in [3, 4, 5, 6] {
            XCTAssertTrue(RingRead.unsolicited(opcode, busy: false, idle: true))
            XCTAssertTrue(RingRead.unsolicited(opcode, busy: false, idle: false))
            XCTAssertFalse(RingRead.unsolicited(opcode, busy: true, idle: false))
        }
        for opcode: UInt8 in [1, 2] {
            XCTAssertTrue(RingRead.unsolicited(opcode, busy: false, idle: true))
            XCTAssertFalse(RingRead.unsolicited(opcode, busy: false, idle: false))
            XCTAssertFalse(RingRead.unsolicited(opcode, busy: true, idle: false))
        }
        for opcode: UInt8? in [nil, 0, 255] {
            XCTAssertFalse(RingRead.unsolicited(opcode, busy: false, idle: true))
        }
        var read = try RingRead(start: 9, end: 10)
        let data = Data([3]) + record()
        XCTAssertThrowsError(try read.receive(data))
        XCTAssertEqual(read.received, 0)
        let begin = Data([5, 0, 0, 0, 0, 0, 0, 0, 9, 0, 0, 0, 1])
        XCTAssertNil(try read.receive(begin))
        XCTAssertNil(try read.receive(data))
        XCTAssertThrowsError(try read.receive(data))
        XCTAssertEqual(read.received, 444)
    }

    func testCompetingTrafficRequiresBurstAndQuietInterval() {
        var traffic = CompetingTraffic()
        XCTAssertTrue(traffic.quiet(at: 0))
        traffic.observe(at: 1)
        XCTAssertFalse(traffic.busy(at: 2))
        XCTAssertFalse(traffic.quiet(at: 2))
        traffic.observe(at: 10)
        XCTAssertFalse(traffic.busy(at: 11))
        traffic.observe(at: 14)
        XCTAssertTrue(traffic.busy(at: 15))
        traffic.observe(at: 26)
        XCTAssertTrue(traffic.busy(at: 40))
        XCTAssertFalse(traffic.busy(at: 41))
        XCTAssertTrue(traffic.quiet(at: 41))
    }

    func testFragmentsWrapAndGap() throws {
        var receiver = LivePackets()
        try receiver.receive(Data([255, 255, 0, 0xb8]))
        try receiver.receive(Data([0, 0, 1, 0xff, 0xfe]))
        try receiver.receive(Data([1, 0, 0]) + packet)
        try receiver.finish()
        XCTAssertEqual(receiver.packets, [packet, packet])
        XCTAssertTrue(receiver.verifies([packet]))
        XCTAssertThrowsError(try receiver.receive(Data([3, 0, 0]) + packet))
        XCTAssertEqual(receiver.gaps, 1)
        XCTAssertFalse(receiver.verifies([packet]))
    }

    func testInterruptedWriteAndCorruptionPreventRelease() throws {
        let store = try spool()
        let id = UUID()
        let current = try info()
        try store.store.files.createDirectory(at: store.raw(id), withIntermediateDirectories: true)
        let stage = try store.store.stagingDirectory(in: store.raw(id))
        try record().write(to: stage.appendingPathComponent("packets.bin"))
        XCTAssertTrue(try store.candidates(device: device, info: current).isEmpty)
        let url = try store.save(record(), device: device, info: current, start: 9, session: id)
        var changed = record()
        changed[3] ^= 1
        try changed.write(to: url.appendingPathComponent("packets.bin"))
        XCTAssertThrowsError(try store.advance(url, device: device, info: current, limit: 15))
        try record().write(to: url.appendingPathComponent("packets.bin"))
        try store.store.files.removeItem(at: url.appendingPathComponent("index.json"))
        XCTAssertThrowsError(try store.advance(url, device: device, info: current, limit: 15))
    }

    func testLiveRecoveryAcrossFlushesCannotAuthorizeReclaim() throws {
        let store = try spool()
        let id = UUID()
        let current = try info()
        let fragments = [Data([255, 255, 0, 0xb8]), Data([0, 0, 1, 0xff, 0xfe])]
        for fragment in fragments {
            let log = LiveLog(packets: [LivePacket(received: Date(), bytes: fragment)])
            let url = try store.save(JSONEncoder().encode(log), device: device, info: current, start: nil, session: id)
            XCTAssertThrowsError(try store.advance(url, device: device, info: current, limit: 15))
        }
        XCTAssertTrue(try store.candidates(device: device, info: current).isEmpty)
        let recovered = try Spool(store.root)
        let wav = try XCTUnwrap(recovered.render(id))
        XCTAssertEqual(try AVAudioFile(forReading: wav).length, 320)
    }

    func testReopenedRingReceiptToLibraryAndFolder() throws {
        let source = try spool()
        let id = UUID()
        let current = try info()
        let receipt = try source.save(record() + record(), device: device, info: current, start: 9, session: id)
        let reopened = try Spool(source.root)
        XCTAssertEqual(try reopened.advance(receipt, device: device, info: current, limit: 11),
                       try current.advance(to: 11))
        let library = try spool().store
        let audio = try XCTUnwrap(reopened.render(id))
        let clip = try library.importAudio(audio, source: "Omi pendant", rawDirectory: reopened.raw(id), id: id)
        XCTAssertEqual(clip.duration, 0.04, accuracy: 0.001)
        _ = try library.importAudio(audio, source: "Omi pendant", rawDirectory: reopened.raw(id), id: id)
        XCTAssertEqual(try library.recordings(), [clip])
        let folder = try spool().root
        try library.selectFolder(folder)
        XCTAssertEqual(try library.publish(clip), .unverified)
        let copy = folder.appendingPathComponent("Omi Recordings/\(try library.relativePath(clip))/raw/\(receipt.lastPathComponent)")
        let (index, bytes) = try reopened.verified(copy)
        XCTAssertEqual(index.start, 9)
        XCTAssertEqual(index.end, 11)
        XCTAssertEqual(bytes, record() + record())
    }

    func testLostAckReplayAndRecovery() throws {
        let store = try spool()
        let id = UUID()
        let current = try info()
        let first = try store.save(record(), device: device, info: current, start: 9, session: id)
        let second = try store.save(record(), device: device, info: current, start: 10, session: id)
        let recovered = try Spool(store.root)
        let candidates = try recovered.candidates(device: device, info: current)
        XCTAssertEqual(candidates.map(\.lastPathComponent), [first, second].map(\.lastPathComponent))
        XCTAssertEqual(try recovered.advance(first, device: device, info: current, limit: 15),
                       try current.advance(to: 10))
        XCTAssertThrowsError(try recovered.advance(second, device: device, info: current, limit: 15))
        XCTAssertThrowsError(try recovered.advance(first, device: UUID(), info: current, limit: 15))
        XCTAssertThrowsError(try recovered.advance(first, device: device, info: info(ring: 43), limit: 15))
        XCTAssertThrowsError(try recovered.advance(first, device: device, info: current, limit: 9))
        XCTAssertEqual(try recovered.candidates(device: device, info: info(read: 10)).map(\.lastPathComponent),
                       [second.lastPathComponent])
        XCTAssertEqual(try recovered.candidates(device: device, info: info(read: 11)), [])
        XCTAssertEqual(try recovered.candidates(device: device, info: info(ring: 43)), [])
        let wav = try XCTUnwrap(recovered.render(id))
        XCTAssertEqual(try AVAudioFile(forReading: wav).length, 640)
        XCTAssertEqual(try recovered.render(id), wav)
    }

    func testAutomaticImportSkipsHistoryAndBoundary() throws {
        let store = try spool()
        var cursor = try AutomaticCursor(device: device, info: info())
        XCTAssertEqual(cursor.next, 16)
        XCTAssertNil(try cursor.read(device: device, info: info(), limit: 15))
        XCTAssertNil(try cursor.read(device: device, info: info(write: 16), limit: 16))
        let latest = try info(write: 80)
        let range = try XCTUnwrap(cursor.read(device: device, info: latest, limit: latest.write))
        XCTAssertEqual(range.start, 16)
        XCTAssertEqual(range.end, 52)
        XCTAssertEqual(range.command.first, 0x11)
        XCTAssertThrowsError(try cursor.read(device: UUID(), info: latest, limit: 80))
        XCTAssertThrowsError(try cursor.read(device: device, info: info(ring: 43), limit: 80))
        XCTAssertThrowsError(try cursor.read(device: device, info: info(write: 13), limit: 13))
        try store.saveCursor(cursor)
        XCTAssertEqual(try Spool(store.root).loadCursor(), cursor)
        try store.clearCursor()
        XCTAssertNil(try store.loadCursor())
    }

    func testAutomaticCursorRequiresVerifiedBytesAndResumesAfterGap() throws {
        let store = try spool()
        var cursor = try AutomaticCursor(device: device, info: info())
        let current = try info(write: 18)
        let range = try XCTUnwrap(cursor.read(device: device, info: current, limit: 18))
        let url = try store.save(record() + record(), device: device, info: current, start: 16, session: UUID())
        try store.saveCursor(cursor)
        try cursor.confirm(url, spool: store, info: current, range: range)
        XCTAssertEqual(cursor.next, 18)
        try store.saveCursor(cursor)
        var restored = try XCTUnwrap(Spool(store.root).loadCursor())
        XCTAssertNil(try restored.read(device: device, info: current, limit: 18))
        let newer = try info(read: 21, write: 24)
        let later = try XCTUnwrap(restored.read(device: device, info: newer, limit: 24))
        XCTAssertEqual(restored.skipped, 3)
        XCTAssertEqual(later.start, 21)
        XCTAssertThrowsError(try restored.confirm(url, spool: store, info: newer, range: later))
        let partial = try store.save(record() + record() + record(), device: device, info: newer, start: 21, session: UUID())
        try record().write(to: partial.appendingPathComponent("packets.bin"))
        XCTAssertThrowsError(try restored.confirm(partial, spool: store, info: newer, range: later))
        XCTAssertEqual(restored.next, 21)
    }

    func testAutomaticImportChecksRangeWhenRingDropsOlderRecords() throws {
        let store = try spool()
        var cursor = try AutomaticCursor(device: device, info: info())
        let current = try info(write: 18)
        let range = try XCTUnwrap(cursor.read(device: device, info: current, limit: 18))
        let saved = try store.save(record() + record(), device: device, info: current, start: 16, session: UUID())
        XCTAssertThrowsError(try cursor.confirm(saved, spool: store, info: info(read: 17, write: 24, dropped: 13),
                                                range: range))
        XCTAssertEqual(cursor.next, 16)
        try cursor.confirm(saved, spool: store, info: info(read: 15, write: 24, dropped: 11), range: range)
        XCTAssertEqual(cursor.next, 18)
    }

    func testAutomaticImportRejectsEmptyAndMalformedAudio() throws {
        let store = try spool()
        var cursor = try AutomaticCursor(device: device, info: info())
        let current = try info(write: 17)
        let range = try XCTUnwrap(cursor.read(device: device, info: current, limit: 17))
        let empty = Data(repeating: 0, count: 444)
        let saved = try store.save(empty, device: device, info: current, start: 16, session: UUID())
        XCTAssertThrowsError(try cursor.confirm(saved, spool: store, info: current, range: range))
        XCTAssertEqual(cursor.next, 16)
        var malformed = record()
        malformed[4] = 161
        XCTAssertThrowsError(try RingRecords(malformed))
        malformed[4] = 1
        XCTAssertThrowsError(try RingRecords(malformed))
        var exact = Data(repeating: 0, count: 440)
        exact.append(3)
        exact.append(packet)
        try RingRecords(exact).validateDecoding()
    }
}
