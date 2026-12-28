import Foundation
import XCTest
@testable import BenchCore

final class FullStorageAlertTests: XCTestCase {
    func testBatteryThresholdsAndAcknowledgment() {
        var alert = BatteryAlert()
        XCTAssertEqual(alert.observe(50, charging: false), 50)
        XCTAssertFalse(alert.pending)
        XCTAssertNil(alert.observe(49, charging: false))
        XCTAssertEqual(alert.observe(25, charging: false), 25)
        XCTAssertTrue(alert.pending)
        alert.acknowledge()
        XCTAssertNil(alert.observe(24, charging: false))
        XCTAssertFalse(alert.pending)
        XCTAssertEqual(alert.observe(10, charging: false), 10)
        XCTAssertTrue(alert.pending)
        XCTAssertNil(alert.observe(10, charging: true))
        XCTAssertFalse(alert.pending)
        XCTAssertNil(alert.observe(60, charging: true))
        XCTAssertEqual(alert.observe(50, charging: false), 50)
    }

    private let device = UUID()

    private func info(_ unread: UInt64 = 100, ring: UInt64 = 1, read: UInt64 = 50) throws -> RingInfo {
        var data = Data([2])
        data.put(read)
        data.put(read + unread)
        data.put(UInt32(100))
        data.put(UInt64(0))
        data.put(UInt16(RingInfo.bytes))
        data.append(contentsOf: [15, 1])
        data.put(ring)
        return try RingInfo(data)
    }

    func testThresholdsAndRepeatedInfoPreserveThreePulseBursts() throws {
        var alert = FullStorageAlert()
        XCTAssertFalse(alert.pending)
        alert.observe(device: device, info: try info(84))
        XCTAssertFalse(alert.pending)
        for (index, delay) in [0.7, 0.7, 3.5, 0.7, 0.7, 3.5].enumerated() {
            alert.observe(device: device, info: try info(85, read: UInt64(index) + 50))
            XCTAssertTrue(alert.pending)
            XCTAssertEqual(alert.nextDelay(), TimeInterval(delay))
        }
    }

    func testAcknowledgmentSuppressesUntilStorageFillsAgain() throws {
        var alert = FullStorageAlert()
        alert.observe(device: device, info: try info(85))
        alert.acknowledge()
        alert.observe(device: device, info: try info(94, read: 51))
        XCTAssertFalse(alert.pending)
        alert.observe(device: device, info: try info(95))
        XCTAssertTrue(alert.pending)
        alert.acknowledge()
        alert.observe(device: device, info: try info(99))
        XCTAssertFalse(alert.pending)
        alert.observe(device: device, info: try info(94))
        alert.observe(device: device, info: try info(95))
        XCTAssertTrue(alert.pending)
        XCTAssertEqual(alert.nextDelay(), 0.7)
    }

    func testReleaseDoesNotDismissPendingAlert() throws {
        var alert = FullStorageAlert()
        alert.observe(device: device, info: try info())
        XCTAssertEqual(alert.nextDelay(), 0.7)
        alert.observe(device: device, info: try info(0))
        XCTAssertTrue(alert.pending)
        XCTAssertEqual(alert.nextDelay(), 0.7)
        alert.acknowledge()
        XCTAssertFalse(alert.pending)
    }

    func testReconnectPreservesPendingBackoffAndAcknowledgment() throws {
        var alert = FullStorageAlert()
        let full = try info()
        let start = Date(timeIntervalSince1970: 100)
        alert.observe(device: device, info: full)
        XCTAssertEqual(alert.nextDelay(at: start), 0.7)
        var reopened = try JSONDecoder().decode(FullStorageAlert.self, from: JSONEncoder().encode(alert))
        XCTAssertEqual(reopened, alert)
        reopened.observe(device: device, info: full)
        XCTAssertTrue(reopened.pending)
        XCTAssertEqual(reopened.remainingDelay(at: start.addingTimeInterval(0.5)), 0.2, accuracy: 0.001)
        XCTAssertEqual(reopened.remainingDelay(at: start.addingTimeInterval(3)), 0)
        XCTAssertEqual(reopened.nextDelay(), 0.7)
        reopened.acknowledge()
        var acknowledged = try JSONDecoder().decode(FullStorageAlert.self, from: JSONEncoder().encode(reopened))
        acknowledged.observe(device: device, info: full)
        XCTAssertFalse(acknowledged.pending)
    }

    func testDeviceAndRingKeepIndependentEpisodes() throws {
        var alert = FullStorageAlert()
        let other = UUID()
        let full = try info()
        alert.observe(device: device, info: full)
        alert.acknowledge()
        alert.observe(device: other, info: full)
        XCTAssertTrue(alert.pending)
        XCTAssertEqual(alert.nextDelay(), 0.7)
        alert.observe(device: device, info: try info(1, ring: 2))
        XCTAssertFalse(alert.pending)
        alert.observe(device: device, info: try info(ring: 2))
        XCTAssertTrue(alert.pending)
        alert.observe(device: device, info: full)
        XCTAssertFalse(alert.pending)
        alert.observe(device: other, info: full)
        XCTAssertTrue(alert.pending)
        XCTAssertEqual(alert.nextDelay(), 0.7)
    }
}
