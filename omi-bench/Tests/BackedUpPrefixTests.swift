import Foundation
import XCTest
@testable import BenchCore

final class BackedUpPrefixTests: XCTestCase {
    private let device = UUID()
    private let files = FileManager.default
    private var root: URL!
    private var spool: Spool!
    private var store: RecordingStore!

    override func setUpWithError() throws {
        root = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        spool = try Spool(root.appendingPathComponent("Pendant"))
        store = try RecordingStore(root: root.appendingPathComponent("Library"))
        try store.selectFolder(root)
    }

    override func tearDownWithError() throws {
        try files.removeItem(at: root)
    }

    private func info(_ read: UInt64 = 10, _ write: UInt64 = 100) throws -> RingInfo {
        var bytes = Data([2])
        bytes.put(read)
        bytes.put(write)
        bytes.put(UInt32(1000))
        bytes.put(UInt64(0))
        bytes.put(UInt16(RingInfo.bytes))
        bytes.append(contentsOf: [15, 1])
        bytes.put(UInt64(42))
        return try RingInfo(bytes)
    }

    private func packet(_ stamp: UInt32 = 3) -> Data {
        var record = Data()
        record.put(stamp)
        record.append(contentsOf: [3, 0xb8, 0xff, 0xfe])
        record.append(Data(repeating: 0, count: RingInfo.bytes - record.count))
        return record
    }

    @discardableResult
    private func archive(_ start: UInt64, _ count: UInt64, stamp: UInt32 = 3,
                         owner: UUID? = nil, publish: Bool = true) throws -> Recording {
        let id = UUID()
        let snapshot = try info(0, 1000)
        var next = start
        while next < start + count {
            let size = min(start + count - next, RingRead.window)
            var bytes = Data()
            for _ in 0..<size { bytes.append(packet(stamp)) }
            _ = try spool.save(bytes, device: owner ?? device, info: snapshot, start: next, session: id)
            next += size
        }
        let audio = try XCTUnwrap(spool.render(id))
        let clip = try store.importAudio(audio, source: "Omi pendant", rawDirectory: spool.raw(id), id: id)
        if publish { _ = try store.publish(clip) }
        return clip
    }

    private func backup(_ clip: Recording) throws -> URL {
        try store.withFolder(create: false) { $0.appendingPathComponent(try store.relativePath(clip)) }
    }

    private func plan(_ read: UInt64 = 10, _ write: UInt64 = 100,
                      through: UInt64? = nil,
                      catalog: BackedUpPrefix.Catalog? = nil,
                      uploaded: @escaping (URL) throws -> Bool = { _ in true }) throws -> BackedUpPrefix {
        try BackedUpPrefix.plan(spool: spool, store: store, device: device, info: info(read, write),
                                through: through, catalog: catalog, uploaded: uploaded)
    }

    func testCatalogIncludesNewSessionsAndReopensPreviouslyExcludedRanges() throws {
        let catalog = BackedUpPrefix.Catalog()
        try archive(10, 4)
        try archive(20, 3)
        XCTAssertEqual(try plan(through: 14, catalog: catalog).end, 14)
        try archive(14, 6)
        XCTAssertEqual(try plan(through: 21, catalog: catalog).end, 21)
        XCTAssertEqual(try plan(through: 23, catalog: catalog).end, 23)
        try archive(18, 2, publish: false)
        let pending = try plan(through: 23, catalog: catalog)
        XCTAssertEqual(pending.end, 18)
        XCTAssertTrue(pending.awaitingBackup)
        XCTAssertNil(pending.prefetch)
    }

    func testCatalogDoesNotCacheUploadProofOrPacketValidation() throws {
        let catalog = BackedUpPrefix.Catalog()
        let clip = try archive(10, 4)
        XCTAssertEqual(try plan(catalog: catalog).end, 14)
        let pending = try plan(catalog: catalog) { _ in false }
        XCTAssertEqual(pending.end, 10)
        XCTAssertTrue(pending.awaitingBackup)
        let chunk = try XCTUnwrap(spool.chunks(clip.id).first)
        let payload = chunk.appendingPathComponent("packets.bin")
        try packet().write(to: payload)
        XCTAssertThrowsError(try plan(catalog: catalog))
    }

    func testCatalogDoesNotExcludeAnUnfinishedSessionThatGrows() throws {
        let catalog = BackedUpPrefix.Catalog()
        let id = UUID()
        let snapshot = try info(0, 100)
        _ = try spool.save(packet(), device: device, info: snapshot, start: 9, session: id)
        XCTAssertEqual(try plan(catalog: catalog).prefetch, 10..<100)
        _ = try spool.save(packet(), device: device, info: snapshot, start: 10, session: id)
        let pending = try plan(catalog: catalog)
        XCTAssertTrue(pending.awaitingBackup)
        XCTAssertEqual(pending.prefetch, 11..<100)
    }

    func testBacklogStopsAtSequentialCursorAndRequiresEveryOverlappingBackup() throws {
        try archive(10, 4)
        try archive(20, 6)
        try archive(92, 8)
        for cursor in [UInt64(9), 10] {
            let empty = try plan(through: cursor) { _ in XCTFail("Unexpected backup check"); return false }
            XCTAssertEqual(empty.end, 10)
            XCTAssertNil(empty.missing)
            XCTAssertNil(empty.prefetch)
            XCTAssertFalse(empty.awaitingBackup)
            XCTAssertFalse(try empty.matchesFolder(store))
        }
        let partial = try plan(through: 12)
        XCTAssertEqual(partial.end, 12)
        XCTAssertNil(partial.missing)
        let gap = try plan(through: 18)
        XCTAssertEqual(gap.end, 14)
        XCTAssertEqual(gap.missing?.end, 18)
        XCTAssertEqual(gap.missingUntil, 18)
        XCTAssertEqual(gap.prefetch, 14..<18)
        let fullGap = try plan(through: 26)
        XCTAssertEqual(fullGap.missingUntil, 20)
        try archive(14, 6)
        let pending = try archive(22, 2)
        let folder = try backup(pending).standardizedFileURL.path
        let waiting = try plan(through: 26) { !$0.standardizedFileURL.path.hasPrefix(folder + "/") }
        XCTAssertEqual(waiting.end, 22)
        XCTAssertTrue(waiting.awaitingBackup)
        XCTAssertEqual(waiting.waitingFor, "iCloud confirmation for metadata.json")
        XCTAssertNil(waiting.missing)
        XCTAssertNil(waiting.prefetch)
        let saved = try plan(through: 26)
        XCTAssertEqual(saved.end, 26)
        XCTAssertNil(saved.missing)
        XCTAssertFalse(saved.awaitingBackup)
    }

    func testPrefetchSkipsPendingAndOverlappingSessionsWithoutExtendingProof() throws {
        try archive(10, 10)
        try archive(12, 3, publish: false)
        try archive(18, 4)
        try archive(24, 2)
        let pending = try plan()
        XCTAssertEqual(pending.end, 12)
        XCTAssertTrue(pending.awaitingBackup)
        XCTAssertNil(pending.missing)
        XCTAssertEqual(pending.prefetch, 22..<24)
        XCTAssertEqual(try plan(through: 23).prefetch, 22..<23)
        XCTAssertNil(try plan(through: 22).prefetch)
        XCTAssertEqual(try plan(21, 100).prefetch, 22..<24)
        try archive(22, 2, publish: false)
        XCTAssertEqual(try plan().prefetch, 26..<100)
        XCTAssertNil(try plan(through: 26).prefetch)
    }

    func testFirstHoleLimitsCopyAndNeverBridgesForeignOrSkippedHistory() throws {
        try archive(15, 2)
        try archive(10, 5, owner: UUID())
        let result = try plan()
        XCTAssertEqual(result.end, 10)
        XCTAssertEqual(result.missing?.start, 10)
        XCTAssertEqual(result.missing?.end, 15)
        XCTAssertEqual(result.missingUntil, 15)
        XCTAssertEqual(result.prefetch, 10..<15)
        XCTAssertFalse(result.awaitingBackup)
        try archive(10, 5)
        let joined = try plan()
        XCTAssertEqual(joined.end, 17)
        XCTAssertEqual(joined.missing?.end, 53)
        XCTAssertEqual(joined.missingUntil, 100)
        XCTAssertEqual(joined.prefetch, 17..<100)
        XCTAssertNil(try plan(100, 100).missing)
    }

    func testReplayFromMiddleOfLongSessionIsBoundedAndRechecksCurrentFiles() throws {
        let clip = try archive(10, 450)
        let first = try plan(10, 460)
        XCTAssertEqual(first.end, 442)
        XCTAssertNil(first.missing)
        XCTAssertNil(first.prefetch)
        let resumed = try plan(442, 460)
        XCTAssertEqual(resumed.end, 460)
        XCTAssertNil(resumed.missing)
        let last = try XCTUnwrap(spool.chunks(clip.id).last)
        let data = last.appendingPathComponent("packets.bin")
        try packet().write(to: data)
        XCTAssertThrowsError(try plan(442, 460))
    }

    func testLocalFolderOrPendingUploadCannotAuthorizeRelease() throws {
        let clip = try archive(10, 2)
        let local = try BackedUpPrefix.plan(spool: spool, store: store, device: device, info: info())
        XCTAssertEqual(local.end, 10)
        XCTAssertTrue(local.awaitingBackup)
        XCTAssertNil(local.missing)
        for name in ["index.json", "packets.bin", "original.wav", "audio.wav", "metadata.json"] {
            let pending = try plan { $0.lastPathComponent != name }
            XCTAssertEqual(pending.end, 10)
            XCTAssertTrue(pending.awaitingBackup)
            XCTAssertNil(pending.missing)
        }
        XCTAssertEqual(try plan().end, 12)
        let path = try backup(clip).appendingPathComponent("audio.wav")
        try files.moveItem(at: path, to: path.deletingLastPathComponent().appendingPathComponent(".audio.wav.icloud"))
        let offloaded = try plan()
        XCTAssertTrue(offloaded.awaitingBackup)
        XCTAssertNil(offloaded.missing)
    }

    func testMissingStampDoesNotTriggerPublicationAndFolderChangesInvalidateProof() throws {
        let clip = try archive(10, 4, publish: false)
        let waiting = try plan()
        XCTAssertEqual(waiting.end, 10)
        XCTAssertTrue(waiting.awaitingBackup)
        let stamp = store.directory(clip.id).appendingPathComponent(".export-date")
        XCTAssertFalse(files.fileExists(atPath: stamp.path))
        _ = try store.publish(clip)
        let saved = try plan()
        XCTAssertEqual(saved.end, 14)
        XCTAssertTrue(try saved.matchesFolder(store))
        let another = root.appendingPathComponent("Other")
        try files.createDirectory(at: another, withIntermediateDirectories: true)
        try store.selectFolder(another)
        XCTAssertFalse(try saved.matchesFolder(store))
        XCTAssertTrue(try plan().awaitingBackup)
    }

    func testUploadMustRemainConfirmedAfterReadingBytes() throws {
        try archive(10, 2)
        var observations = 0
        let result = try plan { file in
            if file.lastPathComponent == "packets.bin" { observations += 1 }
            return observations < 2
        }
        XCTAssertEqual(observations, 2)
        XCTAssertEqual(result.end, 10)
        XCTAssertTrue(result.awaitingBackup)
        XCTAssertNil(result.missing)
    }

    func testAnEmptyRecordInsideAnOtherwiseValidReceiptCannotBeReleased() throws {
        let id = UUID()
        let bytes = packet() + Data(repeating: 0, count: RingInfo.bytes)
        _ = try spool.save(bytes, device: device, info: info(), start: 10, session: id)
        let audio = try XCTUnwrap(spool.render(id))
        let clip = try store.importAudio(audio, source: "Omi pendant", rawDirectory: spool.raw(id), id: id)
        _ = try store.publish(clip)
        XCTAssertThrowsError(try plan())
    }

    func testConflictingDuplicatesAndAlteredCopiesFailClosed() throws {
        let clip = try archive(10, 3)
        try archive(11, 2)
        XCTAssertEqual(try plan().end, 13)
        let audio = try backup(clip).appendingPathComponent("audio.wav")
        let source = try Data(contentsOf: audio)
        try Data(source.dropLast()).write(to: audio)
        XCTAssertThrowsError(try plan())
        try source.write(to: audio)
        let raw = store.directory(clip.id).appendingPathComponent("raw/00000000000000000000/index.json")
        let index = try Data(contentsOf: raw)
        try Data(index.dropLast()).write(to: raw)
        XCTAssertThrowsError(try plan())
        try index.write(to: raw)
        try archive(11, 2, stamp: 4)
        XCTAssertThrowsError(try plan())
    }

    func testReceiptChainCannotCrossForeignWindowOrMissingChunk() throws {
        let clip = try archive(10, 73)
        let chunks = try spool.chunks(clip.id)
        let middle = chunks[1]
        let index = middle.appendingPathComponent("index.json")
        var bad = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: index)) as? [String: Any])
        bad["device"] = UUID().uuidString
        try JSONSerialization.data(withJSONObject: bad).write(to: index)
        XCTAssertThrowsError(try plan())
        try files.removeItem(at: middle)
        XCTAssertThrowsError(try plan())
    }
}
