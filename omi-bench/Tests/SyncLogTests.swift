import XCTest
@testable import BenchCore

final class SyncLogTests: XCTestCase {
    private let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    private var file: URL { root.appendingPathComponent(".sync-history.jsonl") }
    private var log: SyncLog { SyncLog(root: root) }

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: root)
    }

    func testReopenAndLimit() throws {
        XCTAssertTrue(log.recent().isEmpty)
        log.record(.launch)
        log.record(.recordsSaved, records: 36, pending: 72, background: true)
        let entries = log.recent()
        XCTAssertEqual(entries.map(\.event), [.recordsSaved, .launch])
        let saved = try XCTUnwrap(entries.first)
        XCTAssertEqual(saved.records, 36)
        XCTAssertEqual(saved.pending, 72)
        XCTAssertTrue(saved.background)
        XCTAssertEqual(log.recent(limit: 1).map(\.id), [saved.id])
        XCTAssertTrue(log.recent(limit: 0).isEmpty)
    }

    func testDamagedLinesPreserveEarlierAndLaterEvents() throws {
        log.record(.launch)
        let handle = try FileHandle(forWritingTo: file)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data("invalid\n{\"event\":".utf8))
        try handle.close()
        XCTAssertEqual(log.recent().map(\.event), [.launch])
        log.record(.foreground)
        XCTAssertEqual(log.recent().map(\.event), [.foreground, .launch])
    }

    func testConcurrentHandlesAndCompaction() throws {
        let history = log
        DispatchQueue.concurrentPerform(iterations: 120) { index in
            history.record(.passStarted, records: index)
        }
        let entries = log.recent(limit: 120)
        XCTAssertEqual(entries.map(\.records).sorted(), Array(0..<120))
        for index in 0..<2_500 {
            log.record(.passFinished, records: index)
        }
        XCTAssertLessThanOrEqual(try Data(contentsOf: file).count, 256 * 1024)
        XCTAssertEqual(log.recent().map(\.records), Array((2_400..<2_500).reversed()))
        XCTAssertFalse(log.recent(limit: 3_000).contains { $0.event == .passStarted })
    }
}
