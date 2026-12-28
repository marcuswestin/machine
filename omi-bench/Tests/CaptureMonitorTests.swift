import XCTest
@testable import BenchCore

final class CaptureMonitorTests: XCTestCase {
    private func info(write: UInt64, dropped: UInt64 = 0) throws -> RingInfo {
        var bytes = Data([2])
        bytes.put(UInt64(0))
        bytes.put(write)
        bytes.put(UInt32(100))
        bytes.put(dropped)
        bytes.put(UInt16(444))
        bytes.append(contentsOf: [15, 1])
        bytes.put(UInt64(1))
        return try RingInfo(bytes)
    }

    func testOnlyFreshCaughtUpObservationsCount() throws {
        let cursor = try AutomaticCursor(device: UUID(), info: info(write: 9))
        var monitor = CaptureMonitor()
        func check(_ time: Double, _ write: UInt64 = 10, _ mute: Bool? = false) throws -> CaptureCheck? {
            monitor.observe(try info(write: write), cursor: cursor, muted: mute,
                            time: Date(timeIntervalSince1970: time), uptime: time)
        }
        XCTAssertNil(try check(0))
        XCTAssertNil(try check(1))
        XCTAssertEqual(try check(15)?.idleSeconds, 15)
        XCTAssertNil(try check(30, 11))
        XCTAssertNil(try check(45))
        XCTAssertNil(try check(120))
        XCTAssertEqual(try check(135)?.idleSeconds, 15)
        XCTAssertNil(try check(150, 10, nil))
        XCTAssertNil(try check(165, 10, true))
        XCTAssertEqual(try check(180, 10, true)?.muted, true)
        XCTAssertNil(try check(195))
    }
}
