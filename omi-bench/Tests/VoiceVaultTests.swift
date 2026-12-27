import XCTest
@testable import BenchCore

final class VoiceVaultTests: XCTestCase {
    private func location() -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        addTeardownBlock { try FileManager.default.removeItem(at: root) }
        return root
    }

    func testConfirmationAndForgettingAcrossRuns() async throws {
        let root = location()
        let vault = VoiceVault(root: root)
        let first = UUID(), second = UUID()
        try await vault.enroll(name: "  Ana ", embedding: [3, 4], run: first, speaker: "A")
        try await vault.enroll(name: "Bo", embedding: [-4, 3], run: first, speaker: "B")
        let reopened = VoiceVault(root: root)
        let profiles = try await reopened.profiles()
        XCTAssertEqual(profiles.map(\.name), ["Ana", "Bo"])
        let match = try await reopened.suggestion([0.6, 0.8])
        let id = try XCTUnwrap(match?.id)
        XCTAssertEqual(id, profiles.first?.id)
        let before = try await reopened.names(run: second)
        XCTAssertTrue(before.isEmpty)
        try await reopened.confirm(id, run: second, speaker: "B")
        let firstNames = try await reopened.names(run: first)
        let secondNames = try await vault.names(run: second)
        XCTAssertEqual(firstNames, ["A": "Ana", "B": "Bo"])
        XCTAssertEqual(secondNames, ["B": "Ana"])
        XCTAssertEqual(try root.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup, true)
        try await vault.forget(id)
        let remaining = try await reopened.names(run: first)
        let forgotten = try await reopened.names(run: second)
        let forgottenMatch = try await reopened.suggestion([3, 4])
        XCTAssertEqual(remaining, ["B": "Bo"])
        XCTAssertTrue(forgotten.isEmpty)
        XCTAssertNil(forgottenMatch)
        do {
            try await reopened.confirm(id, run: first, speaker: "A")
            XCTFail("Forgotten profiles must not be assignable")
        } catch {}
    }

    func testWeakAndAmbiguousMatchesAreWithheld() async throws {
        let vault = VoiceVault(root: location())
        let run = UUID()
        try await vault.enroll(name: "A", embedding: [1, 0], run: run, speaker: "1")
        let weak = try await vault.suggestion([0.8, 0.6])
        let differentSize = try await vault.suggestion([1, 0, 0])
        XCTAssertNil(weak)
        XCTAssertNil(differentSize)
        try await vault.enroll(name: "B", embedding: [0.96, 0.28], run: run, speaker: "2")
        let ambiguous = try await vault.suggestion([1, 0])
        XCTAssertNil(ambiguous)
    }

    func testInvalidInputAndCorruptStorePreserveExistingProfiles() async throws {
        let root = location()
        let vault = VoiceVault(root: root)
        let run = UUID()
        try await vault.enroll(name: "Ana", embedding: [1, 0], run: run, speaker: "A")
        for vector: [Float] in [[0, 0], [1, .nan], [1, .infinity], []] {
            do {
                try await vault.enroll(name: "Other", embedding: vector, run: run, speaker: "B")
                XCTFail("Invalid embedding accepted")
            } catch {}
        }
        do {
            try await vault.enroll(name: "ana", embedding: [0, 1], run: run, speaker: "B")
            XCTFail("Duplicate name accepted")
        } catch {}
        let profiles = try await vault.profiles()
        XCTAssertEqual(profiles.map(\.name), ["Ana"])
        let file = root.appendingPathComponent("voices.json")
        let damaged = Data("{".utf8)
        try damaged.write(to: file)
        do {
            try await vault.enroll(name: "Bo", embedding: [0, 1], run: run, speaker: "B")
            XCTFail("Corrupt vault silently replaced")
        } catch {}
        XCTAssertEqual(try Data(contentsOf: file), damaged)
    }
}
