import Foundation
import XCTest
@testable import BenchCore

final class FullStorageAlertTests: XCTestCase {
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

    func testOnlyFullStorageTriggersAndRepeatedInfoPreservesBackoff() throws {
        var alert = FullStorageAlert()
        XCTAssertFalse(alert.pending)
        alert.observe(device: device, info: try info(99))
        XCTAssertFalse(alert.pending)
        for (index, delay) in [2, 4, 8, 16, 32, 60, 60, 60].enumerated() {
            alert.observe(device: device, info: try info(read: UInt64(index) + 50))
            XCTAssertTrue(alert.pending)
            XCTAssertEqual(alert.nextDelay(), TimeInterval(delay))
        }
    }

    func testAcknowledgmentSuppressesUntilStorageFillsAgain() throws {
        var alert = FullStorageAlert()
        alert.observe(device: device, info: try info())
        XCTAssertEqual(alert.nextDelay(), 2)
        alert.acknowledge()
        alert.observe(device: device, info: try info(read: 51))
        XCTAssertFalse(alert.pending)
        alert.observe(device: device, info: try info(99))
        XCTAssertFalse(alert.pending)
        alert.observe(device: device, info: try info())
        XCTAssertTrue(alert.pending)
        XCTAssertEqual(alert.nextDelay(), 2)
    }

    func testReleaseDoesNotDismissPendingAlert() throws {
        var alert = FullStorageAlert()
        alert.observe(device: device, info: try info())
        XCTAssertEqual(alert.nextDelay(), 2)
        alert.observe(device: device, info: try info(0))
        XCTAssertTrue(alert.pending)
        XCTAssertEqual(alert.nextDelay(), 4)
        alert.acknowledge()
        XCTAssertFalse(alert.pending)
        alert.observe(device: device, info: try info())
        XCTAssertTrue(alert.pending)
        XCTAssertEqual(alert.nextDelay(), 2)
    }

    func testReconnectPreservesPendingBackoffAndAcknowledgment() throws {
        var alert = FullStorageAlert()
        let full = try info()
        let start = Date(timeIntervalSince1970: 100)
        alert.observe(device: device, info: full)
        XCTAssertEqual(alert.nextDelay(at: start), 2)
        var reopened = try JSONDecoder().decode(FullStorageAlert.self, from: JSONEncoder().encode(alert))
        XCTAssertEqual(reopened, alert)
        reopened.observe(device: device, info: full)
        XCTAssertTrue(reopened.pending)
        XCTAssertEqual(reopened.remainingDelay(at: start.addingTimeInterval(1)), 1)
        XCTAssertEqual(reopened.remainingDelay(at: start.addingTimeInterval(3)), 0)
        XCTAssertEqual(reopened.nextDelay(), 4)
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
        XCTAssertEqual(alert.nextDelay(), 2)
        alert.observe(device: device, info: try info(1, ring: 2))
        XCTAssertFalse(alert.pending)
        alert.observe(device: device, info: try info(ring: 2))
        XCTAssertTrue(alert.pending)
        alert.observe(device: device, info: full)
        XCTAssertFalse(alert.pending)
        alert.observe(device: other, info: full)
        XCTAssertTrue(alert.pending)
        XCTAssertEqual(alert.nextDelay(), 4)
    }
}
