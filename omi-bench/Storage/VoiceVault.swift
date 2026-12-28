import Foundation

struct VoiceProfile: Identifiable, Sendable {
    let id: UUID
    let name: String
}

actor VoiceVault {
    static let shared = VoiceVault()

    private struct Enrollment: Codable {
        let id: UUID
        let name: String
        let embedding: [Double]

        var profile: VoiceProfile { VoiceProfile(id: id, name: name) }
    }

    private struct State: Codable {
        var people: [Enrollment] = []
        var assignments: [UUID: [String: UUID]] = [:]
    }

    private enum VaultError: LocalizedError {
        case invalidInput, duplicateName, missingProfile

        var errorDescription: String? {
            switch self {
            case .invalidInput: "Enter a name and choose a speaker with a usable voice sample."
            case .duplicateName: "This name is already enrolled. Choose the existing profile."
            case .missingProfile: "This voice profile is no longer available."
            }
        }
    }

    private let root: URL
    private var file: URL { root.appendingPathComponent("voices.json") }

    init(root: URL = URL.applicationSupportDirectory.appendingPathComponent("VoiceVault", isDirectory: true)) {
        self.root = root
    }

    private func load() throws -> State {
        do {
            return try JSONDecoder().decode(State.self, from: Data(contentsOf: file))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            return State()
        }
    }

    private func save(_ state: State) throws {
        var directory = root
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        let bytes = try JSONEncoder().encode(state)
        #if os(iOS)
        try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete],
                                              ofItemAtPath: directory.path)
        try bytes.write(to: file, options: [.atomic, .completeFileProtection])
        #else
        try bytes.write(to: file, options: .atomic)
        #endif
    }

    private func unitVector(_ embedding: [Float]) throws -> [Double] {
        guard embedding.count > 1, embedding.allSatisfy(\.isFinite) else { throw VaultError.invalidInput }
        let vector = embedding.map(Double.init)
        let norm = sqrt(vector.reduce(0) { $0 + $1 * $1 })
        guard norm > 0 else { throw VaultError.invalidInput }
        return vector.map { $0 / norm }
    }

    func profiles() throws -> [VoiceProfile] {
        try load().people.map(\.profile)
    }

    func enroll(name: String, embedding: [Float], run: UUID, speaker: String) throws {
        try Task.checkCancellation()
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, !speaker.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else { throw VaultError.invalidInput }
        var state = try load()
        guard !state.people.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame })
        else { throw VaultError.duplicateName }
        let person = Enrollment(id: UUID(), name: name, embedding: try unitVector(embedding))
        state.people.append(person)
        state.assignments[run, default: [:]][speaker] = person.id
        try save(state)
    }

    func forget(_ id: UUID) throws {
        var state = try load()
        state.people.removeAll { $0.id == id }
        state.assignments = state.assignments.compactMapValues { labels in
            let remaining = labels.filter { $0.value != id }
            return remaining.isEmpty ? nil : remaining
        }
        try save(state)
    }

    // Deliberately conservative, uncalibrated hints. Only enroll or confirm
    // can associate a real name with an anonymous speaker.
    func suggestion(_ embedding: [Float]) throws -> VoiceProfile? {
        let vector = try unitVector(embedding)
        let ranked = try load().people.compactMap { person -> (VoiceProfile, Double)? in
            guard person.embedding.count == vector.count else { return nil }
            let score = zip(person.embedding, vector).reduce(0) { $0 + $1.0 * $1.1 }
            return (person.profile, score)
        }.sorted { $0.1 > $1.1 }
        guard let best = ranked.first, best.1 >= 0.85,
              ranked.count < 2 || best.1 - ranked[1].1 >= 0.10 else { return nil }
        return best.0
    }

    func confirm(_ id: UUID, run: UUID, speaker: String) throws {
        try Task.checkCancellation()
        guard !speaker.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw VaultError.invalidInput
        }
        var state = try load()
        guard state.people.contains(where: { $0.id == id }) else { throw VaultError.missingProfile }
        state.assignments[run, default: [:]][speaker] = id
        try save(state)
    }

    func names(run: UUID) throws -> [String: String] {
        let state = try load()
        return (state.assignments[run] ?? [:]).compactMapValues { id in
            state.people.first { $0.id == id }?.name
        }
    }
}
