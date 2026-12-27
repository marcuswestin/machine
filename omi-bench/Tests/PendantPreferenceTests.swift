import XCTest
@testable import BenchCore

final class PendantPreferenceTests: XCTestCase {
    func testLaunchAfterForgetAndSkip() {
        var first = PendantLaunch()
        XCTAssertTrue(first.shouldScan(verified: false, hasSelection: false))
        XCTAssertFalse(first.finished)
        first.finish()
        XCTAssertFalse(first.shouldScan(verified: false, hasSelection: false))
        XCTAssertTrue(first.finished)

        var next = PendantLaunch()
        XCTAssertTrue(next.shouldScan(verified: false, hasSelection: false))
        XCTAssertFalse(next.finished)
        XCTAssertFalse(next.shouldScan(verified: false, hasSelection: false))
    }

    func testSavedDeviceWaitsForVerificationAndDoesNotPromptOnForget() {
        var launch = PendantLaunch()
        XCTAssertFalse(launch.shouldScan(verified: false, hasSelection: true))
        XCTAssertFalse(launch.finished)
        launch.finish()
        XCTAssertFalse(launch.shouldScan(verified: false, hasSelection: false))
        XCTAssertTrue(launch.finished)
        var connected = PendantLaunch()
        XCTAssertFalse(connected.shouldScan(verified: true, hasSelection: true))
        XCTAssertTrue(connected.finished)
    }

    func testRestorePauseForgetAndAmbiguousHistory() throws {
        let suite = UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let preference = PendantPreference(defaults: defaults)
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(suite)
        let spool = try Spool(directory)
        defer { try? FileManager.default.removeItem(at: directory) }
        var bytes = Data([2])
        bytes.put(UInt64(0))
        bytes.put(UInt64(1))
        bytes.put(UInt32(2000))
        bytes.put(UInt64(0))
        bytes.put(UInt16(444))
        bytes.append(contentsOf: [15, 1])
        bytes.put(UInt64(10))
        let info = try RingInfo(bytes)
        func save(_ device: UUID) throws {
            _ = try spool.save(Data(repeating: 0, count: 444), device: device, info: info, start: 0, session: UUID())
        }
        let id = UUID()
        try save(id)
        try preference.migrate(spool)
        XCTAssertEqual(PendantPreference(defaults: defaults).automatic, id)
        preference.pause()
        XCTAssertNil(preference.automatic)
        XCTAssertEqual(preference.id, id)
        preference.remember(id)
        XCTAssertEqual(preference.automatic, id)
        preference.forget()
        try preference.migrate(spool)
        XCTAssertNil(preference.id)
        defaults.removePersistentDomain(forName: suite)
        try save(UUID())
        try preference.migrate(spool)
        XCTAssertNil(preference.automatic)
    }
}
