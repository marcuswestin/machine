import AVFoundation
import XCTest
@testable import BenchCore

final class BLETests: XCTestCase {
    private let device = UUID()
    private let packet = Data([0xb8, 0xff, 0xfe])

    private func info(read: UInt64 = 9, write: UInt64 = 15, ring: UInt64 = 42,
                      caps: UInt8 = 15, dropped: UInt64 = 5, capacity: UInt32 = 100) throws -> RingInfo {
        var bytes = Data([2])
        bytes.put(read)
        bytes.put(write)
        bytes.put(capacity)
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

    func testActionReadsBothSidesWithoutMovingImportCursor() throws {
        let before = try info(read: 4, write: 200, capacity: 400)
        let after = try info(read: 4, write: 220, capacity: 400)
        let marker = PendantBookmark(device: device, ring: before.ring, date: Date())
        var capture = ActionCapture(marker: marker)
        let first = try XCTUnwrap(capture.read(before, at: marker.date))
        XCTAssertEqual(first.start, 56)
        XCTAssertEqual(first.end, 200)
        let pre = (0..<144).reduce(into: Data()) { raw, _ in raw.append(record()) }
        try capture.append(pre, range: first, info: before)
        let next = try XCTUnwrap(capture.read(after, at: marker.date.addingTimeInterval(1)))
        XCTAssertEqual(next.start, 200)
        XCTAssertEqual(next.end, 220)
        let post = (0..<20).reduce(into: Data()) { raw, _ in raw.append(record()) }
        try capture.append(post, range: next, info: after)
        XCTAssertEqual(capture.anchor, 2.88, accuracy: 0.001)
        XCTAssertEqual(capture.duration, 3.28, accuracy: 0.001)
        XCTAssertThrowsError(try capture.append(post, range: next, info: after))
        XCTAssertThrowsError(try capture.read(info(read: 4, write: 220, ring: 99, capacity: 400), at: Date()))
    }

    func testSingleTapRequiresExactlyTwoLittleEndianWords() {
        let tap = Data([1, 0, 0, 0, 0, 0, 0, 0])
        XCTAssertTrue(PendantButtonEvent.isSingleTap(tap))
        XCTAssertFalse(PendantButtonEvent.isDoubleTap(tap))
        XCTAssertFalse(PendantButtonEvent.isSingleTap(Data([4, 0, 0, 0, 0, 0, 0, 0]))) // Press
        XCTAssertFalse(PendantButtonEvent.isSingleTap(Data([5, 0, 0, 0, 0, 0, 0, 0]))) // Release
        XCTAssertTrue(PendantButtonEvent.isHoldRelease(Data([5, 0, 0, 0, 0, 0, 0, 0])))
        XCTAssertFalse(PendantButtonEvent.isHoldRelease(tap))
        XCTAssertFalse(PendantButtonEvent.isSingleTap(Data([2, 0, 0, 0, 0, 0, 0, 0, 19, 0, 0, 0])))
        XCTAssertFalse(PendantButtonEvent.isSingleTap(tap.dropLast()))
        XCTAssertFalse(PendantButtonEvent.isSingleTap(tap + Data([0, 0, 0, 0])))
        XCTAssertFalse(PendantButtonEvent.isSingleTap(Data([0, 0, 0, 1, 0, 0, 0, 0])))
        XCTAssertFalse(PendantButtonEvent.isSingleTap(Data([1, 0, 0, 0, 1, 0, 0, 0])))
    }

    func testOnlyDoubleTapNotificationsRequestMicrophoneChanges() {
        let tap = Data([2, 0, 0, 0, 0, 0, 0, 0, 19, 0, 0, 0])
        XCTAssertTrue(PendantButtonEvent.isDoubleTap(tap))
        XCTAssertFalse(PendantButtonEvent.isDoubleTap(tap.prefix(8)))
        XCTAssertFalse(PendantButtonEvent.isDoubleTap(Data([2])))
        for event: UInt8 in [0, 1, 3, 4, 5] {
            var other = tap
            other[0] = event
            XCTAssertFalse(PendantButtonEvent.isDoubleTap(other))
        }
    }

    func testPendantConfirmationPulseTiming() {
        XCTAssertEqual(PendantPulsePattern.reconnect.command, 3)
        XCTAssertEqual(PendantPulsePattern.reconnect.count, 3)
        XCTAssertEqual(PendantPulsePattern.reconnect.initialDelay, 0)
        XCTAssertEqual(PendantPulsePattern.reconnect.intervalAfterAck, 750)
    }

    func testStageFeedbackByDuration() {
        let fourth = PendantPulsePattern.stage(4)
        XCTAssertEqual(fourth.command, 1)
        XCTAssertEqual(fourth.count, 2)
        XCTAssertEqual(fourth.duration, 100)
        XCTAssertEqual(fourth.intervalAfterAck, 163)
        for (stage, duration) in [(1, 100), (2, 300), (3, 500)] {
            let pattern = PendantPulsePattern.stage(stage)
            XCTAssertEqual(pattern.kind, .stage)
            XCTAssertEqual(pattern.command, UInt8(stage))
            XCTAssertEqual(pattern.duration, duration)
            XCTAssertEqual(pattern.count, 1)
            XCTAssertEqual(pattern.initialDelay, 100)
        }
    }

    func testMuteFeedbackOnlyOnConfirmedChanges() {
        var feedback = PendantMuteFeedback()
        XCTAssertNil(feedback.confirm(false))
        XCTAssertNil(feedback.confirm(nil))
        let mute = feedback.confirm(true)
        XCTAssertEqual(mute?.command, 2)
        XCTAssertEqual(mute?.duration, 300)
        XCTAssertEqual(mute?.count, 2)
        XCTAssertEqual(mute?.intervalAfterAck, 340)
        XCTAssertEqual(mute?.initialDelay, 0)
        XCTAssertNil(feedback.confirm(true))
        XCTAssertNil(feedback.confirm(nil))
        let unmute = feedback.confirm(false)
        XCTAssertEqual(unmute?.command, 1)
        XCTAssertEqual(unmute?.duration, 100)
        XCTAssertEqual(unmute?.count, 2)
        XCTAssertEqual(unmute?.initialDelay, 0)
        XCTAssertEqual(unmute?.intervalAfterAck, 140)
        XCTAssertNil(feedback.confirm(false))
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

    func testBackedUpReleaseRequiresFreshScopeAndReconcilesLostAcknowledgement() throws {
        let ring = try info()
        let cursor = try AutomaticCursor(device: device, info: ring)
        var release = ReleaseAuthorization(cursor: cursor)
        let other = try AutomaticCursor(device: UUID(), info: ring)
        XCTAssertThrowsError(try release.prepare(through: 12, planned: ring, fresh: ring, cursor: other))
        for changed in [try info(read: 10), try info(ring: 43), try info(dropped: 6), try info(write: 14)] {
            XCTAssertThrowsError(try release.prepare(through: 12, planned: ring, fresh: changed, cursor: cursor))
        }
        let fresh = try info(write: 18)
        XCTAssertThrowsError(try release.prepare(through: 17, planned: fresh, fresh: fresh, cursor: cursor))
        XCTAssertEqual(try release.prepare(through: 12, planned: ring, fresh: fresh, cursor: cursor),
                       try fresh.advance(to: 12))
        let storage = try spool()
        try storage.saveRelease(release)
        var restored = try XCTUnwrap(storage.loadRelease())
        XCTAssertEqual(restored.pending?.count, Int(12 - ring.read))
        XCTAssertThrowsError(try restored.prepare(through: 12, planned: ring, fresh: fresh, cursor: cursor))
        XCTAssertThrowsError(try restored.reconcile(ring))
        XCTAssertThrowsError(try restored.reconcile(info(read: 12, dropped: 6)))
        XCTAssertThrowsError(try restored.reconcile(info(read: 13)))
        XCTAssertThrowsError(try restored.reconcile(info(read: 12, ring: 43)))
        try restored.reconcile(info(read: 12, write: 18))
        XCTAssertNil(restored.pending)
        try storage.saveRelease(nil)
        XCTAssertNil(try storage.loadRelease())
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
    }

    func testBatchedReadUsesSmallDurableReceiptsAndResumesAtConfirmedEnd() throws {
        let storage = try spool()
        let session = UUID()
        let initial = try info(write: 15)
        var cursor = try AutomaticCursor(device: device, info: initial)
        let ring = try info(write: 160, capacity: 500)
        let request = try XCTUnwrap(cursor.read(device: device, info: ring, limit: 160, maxRecords: 144))
        XCTAssertEqual(request.windowCount, 4)
        XCTAssertEqual(request.command.number(at: 9, as: UInt32.self), 144)
        let payload = (0..<144).reduce(into: Data()) { data, _ in data.append(record()) }
        XCTAssertThrowsError(try storage.saveBatch(payload.dropLast(), cursor: &cursor, info: ring,
                                                   range: request, session: session, latest: false))
        XCTAssertEqual(cursor.next, 16)
        try storage.saveBatch(payload, cursor: &cursor, info: ring, range: request, session: session, latest: false)
        XCTAssertEqual(try storage.loadCursor()?.next, 160)
        let receipts = try storage.chunks(session).map { try storage.verified($0).0 }
        XCTAssertEqual(receipts.map(\.start), [16, 52, 88, 124])
        XCTAssertEqual(receipts.map(\.end), [52, 88, 124, 160])
    }

    func testInterruptedBatchResumesAfterEachDurableWindow() throws {
        for committed in 0...4 {
            let storage = try spool()
            let session = UUID()
            let ring = try info(write: 200, capacity: 500)
            var cursor = try AutomaticCursor(device: device, info: info())
            let first = try RingRead(start: 16, end: 52)
            let payload = (0..<36).reduce(into: Data()) { data, _ in data.append(record()) }
            try storage.saveBatch(payload, cursor: &cursor, info: ring, range: first, session: session, latest: false)
            let batch = try RingRead.batch(start: 52, end: 196)
            try cursor.beginBatch(in: storage, info: ring, range: batch, session: session, latest: false)
            for index in 0..<committed {
                _ = try storage.save(payload, device: device, info: ring, start: 52 + UInt64(index) * 36, session: session)
            }
            let reopened = try Spool(storage.root)
            var restored = try XCTUnwrap(reopened.loadCursor())
            let expected = 52 + UInt64(committed) * 36
            XCTAssertEqual(restored.next, expected)
            XCTAssertEqual(try reopened.loadCursor(), restored)
            XCTAssertEqual(try restored.read(device: device, info: ring, limit: 200)?.start, expected)
            XCTAssertNotNil(try reopened.render(session))
        }
    }

    func testInterruptedSampleDoesNotAdvanceSequentialCursor() throws {
        let storage = try spool()
        var cursor = try AutomaticCursor(device: device, info: info())
        let ring = try info(write: 908, capacity: 2000)
        let sample = try XCTUnwrap(cursor.latestRead(device: device, info: ring))
        let session = UUID()
        try cursor.beginBatch(in: storage, info: ring, range: sample, session: session, latest: true)
        let data = (0..<36).reduce(into: Data()) { bytes, _ in bytes.append(record()) }
        _ = try storage.save(data, device: device, info: ring, start: sample.start, session: session)
        let restored = try XCTUnwrap(storage.loadCursor())
        XCTAssertEqual(restored.next, 16)
        XCTAssertNil(try restored.latestRead(device: device, info: ring))
        XCTAssertEqual(restored.pendingRecords(in: ring), 856)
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

    func testCatchUpStopsAtOriginalHeadWhilePendantContinuesRecording() {
        let now = Date()
        let pass = AutomaticPass(now: now, foreground: false, scheduledUntil: now.addingTimeInterval(90),
                                 next: 900, write: 2_000, through: 1_000)
        XCTAssertEqual(pass.limit, 1_000)
        let finished = AutomaticPass(now: now, foreground: false, scheduledUntil: now.addingTimeInterval(90),
                                     next: 1_100, write: 2_000, through: 1_000)
        XCTAssertEqual(finished.limit, 1_100)
    }

    func testAutomaticPassBoundsBacklogAndLeavesTimeForCommit() {
        let now = Date(timeIntervalSince1970: 100)
        let foreground = AutomaticPass(now: now, foreground: true, scheduledUntil: nil,
                                       next: 10, write: 190_000)
        XCTAssertEqual(foreground.windows, 12)
        XCTAssertEqual(foreground.limit, 442)
        let reconnect = AutomaticPass(now: now, foreground: false, scheduledUntil: nil,
                                      next: 10, write: 190_000)
        XCTAssertEqual(reconnect.limit, 82)
        XCTAssertEqual(reconnect.deadline, now.addingTimeInterval(6))
        let refresh = AutomaticPass(now: now, foreground: false, scheduledUntil: now.addingTimeInterval(18),
                                    next: 10, write: 190_000)
        XCTAssertEqual(refresh.limit, 874)
        XCTAssertEqual(refresh.deadline, now.addingTimeInterval(16))
        let charging = AutomaticPass(now: now, foreground: false, scheduledUntil: now.addingTimeInterval(90),
                                     next: 10, write: 190_000)
        XCTAssertEqual(charging.limit, 4_330)
        XCTAssertEqual(charging.deadline, now.addingTimeInterval(88))
        let small = AutomaticPass(now: now, foreground: true, scheduledUntil: nil,
                                  next: UInt64.max - 1, write: UInt64.max)
        XCTAssertEqual(small.limit, UInt64.max)
        let boundary = AutomaticPass(now: now, foreground: true, scheduledUntil: nil,
                                     next: 16, write: 15)
        XCTAssertEqual(boundary.limit, 16)
        XCTAssertEqual(AutomaticPass.retryDelay(backlog: 190_000, madeProgress: true), 1.5)
        XCTAssertEqual(AutomaticPass.retryDelay(backlog: 190_000, madeProgress: false), 15)
        XCTAssertEqual(AutomaticPass.retryDelay(backlog: 12, madeProgress: true), 15)
        XCTAssertEqual(AutomaticPass.retryDelay(backlog: 0, madeProgress: true), 60)
    }

    func testReleaseScheduleReservesImportCapacityDuringBacklog() {
        let now = Date(timeIntervalSince1970: 100)
        let pass = AutomaticPass(now: now, foreground: true, scheduledUntil: nil, next: 100, write: 190_000)
        func allowed(_ windows: Int, foreground: Bool = true, handoff: Bool = false) -> Bool {
            ReleaseSchedule.shouldPlan(now: now, nextCheck: now, read: 10, write: 190_000, cursor: 100,
                                       remainingWindows: windows, deadline: pass.deadline,
                                       foreground: foreground, handoff: handoff)
        }
        XCTAssertTrue(allowed(pass.windows))
        XCTAssertTrue(allowed(4))
        XCTAssertFalse(allowed(3))
        XCTAssertFalse(allowed(2))
        XCTAssertFalse(allowed(0))
        XCTAssertFalse(allowed(pass.windows, foreground: false))
        XCTAssertFalse(allowed(pass.windows, handoff: true))
    }

    func testReleaseScheduleChecksClockAndAvailableHistoryAtStartup() {
        let now = Date(timeIntervalSince1970: 100)
        let deadline = now.addingTimeInterval(20)
        func allowed(read: UInt64 = 10, cursor: UInt64 = 20, windows: Int = 1,
                     nextCheck: Date = .distantPast, at time: Date, handoff: Bool = false) -> Bool {
            ReleaseSchedule.shouldPlan(now: time, nextCheck: nextCheck, read: read, write: 20, cursor: cursor,
                                       remainingWindows: windows, deadline: deadline,
                                       foreground: false, handoff: handoff)
        }
        XCTAssertTrue(allowed(at: now))
        XCTAssertTrue(allowed(cursor: 21, at: now))
        XCTAssertFalse(allowed(read: 20, cursor: 21, at: now))
        XCTAssertFalse(allowed(cursor: 10, at: now))
        XCTAssertFalse(allowed(windows: 0, at: now))
        XCTAssertFalse(allowed(at: now, handoff: true))
        XCTAssertFalse(allowed(nextCheck: now.addingTimeInterval(1), at: now))
        XCTAssertTrue(allowed(nextCheck: now, at: now))
        XCTAssertFalse(allowed(at: deadline))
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

    func testHistoryBatchPreservesSequentialCursorAndSplitsReceipts() throws {
        let store = try spool()
        let cursor = try AutomaticCursor(device: device, info: info(read: 0, write: 250, capacity: 1000))
        try store.saveCursor(cursor)
        let snapshot = try info(read: 0, write: 500, capacity: 1000)
        let range = try RingRead.batch(start: 5, end: 150)
        let session = UUID()
        let data = (0..<145).reduce(into: Data()) { bytes, _ in bytes.append(record()) }
        try store.saveHistory(data, device: device, info: snapshot, range: range, session: session)
        let receipts = try store.chunks(session).map { try store.verified($0).0 }
        XCTAssertEqual(receipts.map(\.start), [5, 41, 77, 113, 149])
        XCTAssertEqual(receipts.map(\.end), [41, 77, 113, 149, 150])
        XCTAssertEqual(try store.loadCursor(), cursor)
        XCTAssertThrowsError(try store.saveHistory(data.dropLast(), device: device, info: snapshot,
                                                   range: range, session: UUID()))
        let incomplete = UUID()
        let missing = data.dropLast(RingInfo.bytes) + Data(repeating: 0, count: RingInfo.bytes)
        XCTAssertThrowsError(try store.saveHistory(missing, device: device, info: snapshot,
                                                   range: range, session: incomplete))
        XCTAssertFalse(store.store.files.fileExists(atPath: store.raw(incomplete).path))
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
        XCTAssertFalse(library.needsPendantRecovery(id, spool: reopened))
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

    func testPendingGapsOnlyCountAvailableRecordsInTheActiveBatch() throws {
        let cursor = try AutomaticCursor(device: device, info: info())
        let current = try info(read: 20, write: 90)
        let source = SourceRange(recordingID: UUID(), runID: nil, start: 0, end: 1)
        func gap(_ missing: Range<UInt64>) -> TimelineSpan {
            let position = RingPosition(device: device, ring: current.ring,
                                        next: missing.upperBound + 2, dropped: current.dropped)
            return TimelineSpan(source: source, date: nil, position: position,
                                continuity: .gap, gapRecords: missing)
        }
        let first = gap(15..<30)
        let second = gap(52..<68)
        let batch = try RingRead(start: 20, end: 52)
        XCTAssertEqual(cursor.pendingRecords(in: current, for: first), 10)
        XCTAssertEqual(cursor.pendingRecords(in: current, for: second), 16)
        XCTAssertEqual(cursor.pendingRecords(in: current, for: first, overlapping: batch), 10)
        XCTAssertEqual(cursor.pendingRecords(in: current, for: second, overlapping: batch), 0)
        let next = try RingRead(start: 52, end: 60)
        XCTAssertEqual(cursor.pendingRecords(in: current, for: first, overlapping: next), 0)
        XCTAssertEqual(cursor.pendingRecords(in: current, for: second, overlapping: next), 8)
        XCTAssertEqual(cursor.pendingRecords(in: current, for: gap(9..<16)), 0)
        XCTAssertEqual(cursor.pendingRecords(in: current, for: gap(89..<92)), 0)
    }

    func testLatestSamplesAreDurableAndSkippedOnlyAtTheSequentialFrontier() throws {
        let storage = try spool()
        var cursor = try AutomaticCursor(device: device, info: info())
        let current = try info(write: 908, capacity: 2_000)
        let latest = try XCTUnwrap(cursor.latestRead(device: device, info: current))
        XCTAssertEqual(latest.start, 872)
        XCTAssertEqual(latest.end, 908)
        let bytes = (0..<36).reduce(into: Data()) { data, _ in data.append(record()) }
        let url = try storage.save(bytes, device: device, info: current, start: latest.start, session: UUID())
        XCTAssertThrowsError(try cursor.confirm(url, spool: storage, info: current, range: latest))
        try cursor.confirm(url, spool: storage, info: current, range: latest, latest: true)
        XCTAssertEqual(cursor.next, 16)
        XCTAssertEqual(cursor.pendingRecords(in: current), 856)
        let position = RingPosition(device: device, ring: current.ring, next: 910, dropped: current.dropped)
        let source = SourceRange(recordingID: UUID(), runID: nil, start: 0, end: 1)
        let newer = try info(write: 910, capacity: 2_000)
        let gapAfterSample = TimelineSpan(source: source, date: nil, position: position,
                                          continuity: .gap, gapRecords: 880..<909)
        XCTAssertEqual(cursor.pendingRecords(in: newer, for: gapAfterSample), 1)
        XCTAssertEqual(cursor.pendingRecords(in: newer, for: gapAfterSample, overlapping: latest), 0)
        XCTAssertNil(try cursor.latestRead(device: device, info: current))
        try storage.saveCursor(cursor)
        var restored = try XCTUnwrap(Spool(storage.root).loadCursor())
        XCTAssertEqual(restored, cursor)
        let first = try XCTUnwrap(restored.read(device: device, info: current, limit: 908))
        XCTAssertEqual(first.start, 16)
        let wide = try XCTUnwrap(restored.read(device: device, info: current, limit: 908, maxRecords: 432))
        XCTAssertEqual(wide.end, 448)
        XCTAssertThrowsError(try restored.read(device: device, info: current, limit: 908, maxRecords: 0))
        let beforeSample = try info(read: 870, write: 909)
        let gap = try XCTUnwrap(restored.read(device: device, info: beforeSample, limit: 909))
        XCTAssertEqual(gap.start, 870)
        XCTAssertEqual(gap.end, 872)
        let prefix = try storage.save(record() + record(), device: device, info: beforeSample,
                                      start: gap.start, session: UUID())
        try restored.confirm(prefix, spool: storage, info: beforeSample, range: gap)
        XCTAssertEqual(restored.next, 908)
        XCTAssertEqual(restored.skipped, 854)
        XCTAssertEqual(restored.pendingRecords(in: beforeSample), 1)
        let afterSample = try XCTUnwrap(restored.read(device: device, info: beforeSample, limit: 909))
        XCTAssertEqual(afterSample.start, 908)
        XCTAssertEqual(afterSample.end, 909)
        try Data().write(to: url.appendingPathComponent("packets.bin"))
        XCTAssertThrowsError(try storage.loadCursor())
    }

    func testLatestSamplesStayDisjointAcrossOverwritesAndRestart() throws {
        let storage = try spool()
        var cursor = try AutomaticCursor(device: device, info: info())
        let first = try info(write: 1_200, capacity: 2_000)
        let next = try info(write: 1_218, capacity: 2_000)
        let later = try info(write: 1_300, capacity: 2_000)
        for snapshot in [first, next, later] {
            let read = try XCTUnwrap(cursor.latestRead(device: device, info: snapshot))
            let bytes = (read.start..<read.end).reduce(into: Data()) { data, _ in data.append(record()) }
            let url = try storage.save(bytes, device: device, info: snapshot, start: read.start, session: UUID())
            try cursor.confirm(url, spool: storage, info: snapshot, range: read, latest: true)
            XCTAssertThrowsError(try cursor.confirm(url, spool: storage, info: snapshot, range: read, latest: true))
            XCTAssertNil(try cursor.latestRead(device: device, info: snapshot))
        }
        XCTAssertEqual(cursor.pendingRecords(in: later), 1_194)
        XCTAssertNil(cursor.pendingRecords(in: first))
        XCTAssertThrowsError(try cursor.latestRead(device: UUID(), info: later))
        XCTAssertThrowsError(try cursor.latestRead(device: device, info: info(write: 1_300, ring: 43, capacity: 2_000)))
        try storage.saveCursor(cursor)
        var restored = try XCTUnwrap(storage.loadCursor())
        let merged = try info(read: 1_185, write: 1_301, dropped: 200, capacity: 2_000)
        let gap = try XCTUnwrap(restored.read(device: device, info: merged, limit: 1_301, maxRecords: 432))
        XCTAssertEqual(gap.start, 1_218)
        XCTAssertEqual(gap.end, 1_264)
        XCTAssertEqual(restored.skipped, 1_148)
        XCTAssertEqual(restored.pendingRecords(in: merged), 47)
        let overwritten = try info(read: 1_301, write: 1_302, dropped: 300)
        let last = try XCTUnwrap(restored.read(device: device, info: overwritten, limit: 1_302))
        XCTAssertEqual(last.start, 1_301)
        XCTAssertEqual(restored.skipped, 1_195)
        XCTAssertEqual(restored.pendingRecords(in: overwritten), 1)
    }

    func testAutomaticCursorRequiresVerifiedBytesAndResumesAfterGap() throws {
        let store = try spool()
        var cursor = try AutomaticCursor(device: device, info: info())
        let current = try info(write: 18)
        let range = try XCTUnwrap(cursor.read(device: device, info: current, limit: 18))
        let url = try store.save(record() + record(), device: device, info: current, start: 16, session: UUID())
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
        let records = try RingRecords(exact)
        XCTAssertEqual(records.packets, [packet])
        try records.validateDecoding()
    }
}
