import Darwin
import Foundation

enum StoreError: LocalizedError {
    case driveOffline, invalidAudio, invalidResult, conflict, noFolder, accessDenied

    var errorDescription: String? {
        switch self {
        case .driveOffline: "iCloud Drive is unavailable. Check iCloud Drive in Settings and pull to retry."
        case .invalidAudio: "Audio could not be decoded completely."
        case .invalidResult: "Transcript or timing data is invalid."
        case .conflict: "A different file already exists for this identifier."
        case .noFolder: "Choose the Omi Recordings folder in iCloud Drive."
        case .accessDenied: "Select the folder again to restore access."
        }
    }
}

public struct RecordingStore: Sendable {
    static let changed = Notification.Name("OmiBench.recordingCommitted")
    let root: URL
    var files: FileManager { .default }

    public init() throws {
        let support = try FileManager.default.url(for: .applicationSupportDirectory,
                                                  in: .userDomainMask, appropriateFor: nil, create: true)
        try self.init(root: support.appendingPathComponent("Recordings", isDirectory: true))
    }

    public init(root: URL) throws {
        self.root = root
        try files.createDirectory(at: root, withIntermediateDirectories: true)
        #if os(iOS)
        // The user explicitly chooses where to send copies of private audio.
        var directory = root
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
        #endif
    }

    func directory(_ id: UUID) -> URL {
        root.appendingPathComponent(id.uuidString, isDirectory: true)
    }

    public func wav(_ recording: Recording) -> URL {
        directory(recording.id).appendingPathComponent("audio.wav")
    }

    public func recordings() throws -> [Recording] {
        try children(root).compactMap { url in
            guard let id = UUID(uuidString: url.lastPathComponent) else { return nil }
            return try readRecording(id)
        }.sorted { $0.created > $1.created }
    }

    func children(_ url: URL) throws -> [URL] {
        try files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
    }

    private func readRecording(_ id: UUID) throws -> Recording {
        let data = try Data(contentsOf: directory(id).appendingPathComponent("metadata.json"))
        let recording = try JSONDecoder().decode(Recording.self, from: data)
        guard recording.id == id, recording.duration > 0, recording.duration.isFinite,
              files.fileExists(atPath: wav(recording).path) else { throw StoreError.invalidAudio }
        return recording
    }

    // A failed conversion leaves the original in its hidden staging directory.
    // A retry targets the same immutable recording only for identical bytes.
    public func importAudio(_ url: URL, source: String, metadata: Data? = nil,
                            rawDirectory: URL? = nil, id: UUID = UUID()) throws -> Recording {
        let destination = directory(id)
        let original = url.pathExtension.isEmpty ? "original" : "original." + url.pathExtension
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        if files.fileExists(atPath: destination.path) {
            let existing = try readRecording(id)
            let raw = destination.appendingPathComponent("raw", isDirectory: true)
            let info = destination.appendingPathComponent("source.json")
            guard existing.source == source,
                  files.contentsEqual(atPath: destination.appendingPathComponent(original).path, andPath: url.path),
                  try metadata.map({ try Data(contentsOf: info) == $0 }) ?? !files.fileExists(atPath: info.path),
                  rawDirectory.map({ files.contentsEqual(atPath: raw.path, andPath: $0.path) }) ??
                    !files.fileExists(atPath: raw.path) else { throw StoreError.conflict }
            return existing
        }
        let stage = try stagingDirectory(in: root)
        let copy = stage.appendingPathComponent(original)
        var coordinationError: NSError?
        var copyError: Error?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &coordinationError) { input in
            do {
                try files.copyItem(at: input, to: copy)
                guard files.contentsEqual(atPath: input.path, andPath: copy.path) else {
                    throw StoreError.invalidAudio
                }
            } catch { copyError = error }
        }
        if let coordinationError { throw coordinationError }
        if let copyError { throw copyError }
        try flush(copy)
        if let rawDirectory {
            let raw = stage.appendingPathComponent("raw", isDirectory: true)
            try files.copyItem(at: rawDirectory, to: raw)
            guard files.contentsEqual(atPath: rawDirectory.path, andPath: raw.path) else {
                throw StoreError.invalidAudio
            }
            try flush(raw)
        }
        if let metadata { try metadata.write(to: stage.appendingPathComponent("source.json")) }
        try flush(stage)
        try flushDirectory(root)

        let duration = try normalizeAudio(from: copy, to: stage.appendingPathComponent("audio.wav"))
        let recording = Recording(id: id, created: Date(), source: source, duration: duration)
        try encode(recording, to: stage.appendingPathComponent("metadata.json"))
        try commit(stage, as: destination)
        NotificationCenter.default.post(name: Self.changed, object: id)
        return recording
    }

    public func save(_ result: Transcript) throws {
        let recording = try readRecording(result.recordingID)
        try result.validate(for: recording)
        let parent = directory(recording.id)
        let destination = parent.appendingPathComponent(result.id.uuidString, isDirectory: true)
        if files.fileExists(atPath: destination.path) {
            guard try readResult(destination, for: recording) == result else { throw StoreError.conflict }
            return
        }
        let stage = try stagingDirectory(in: parent)
        try encode(result, to: stage.appendingPathComponent("transcript.json"))
        try Data(result.markdown.utf8).write(to: stage.appendingPathComponent("transcript.md"))
        try commit(stage, as: destination)
        NotificationCenter.default.post(name: Self.changed, object: recording.id)
    }

    public func results(_ recording: Recording) throws -> [Transcript] {
        guard try readRecording(recording.id) == recording else { throw StoreError.conflict }
        return try children(directory(recording.id)).compactMap { url in
            guard UUID(uuidString: url.lastPathComponent) != nil else { return nil }
            return try readResult(url, for: recording)
        }.sorted { $0.created < $1.created }
    }

    private func readResult(_ url: URL, for recording: Recording) throws -> Transcript {
        let data = try Data(contentsOf: url.appendingPathComponent("transcript.json"))
        let result = try JSONDecoder().decode(Transcript.self, from: data)
        try result.validate(for: recording)
        guard result.id.uuidString == url.lastPathComponent,
              try Data(contentsOf: url.appendingPathComponent("transcript.md")) == Data(result.markdown.utf8)
        else { throw StoreError.invalidResult }
        return result
    }

    private func encode<T: Encodable>(_ value: T, to url: URL) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        try encoder.encode(value).write(to: url)
    }

    func stagingDirectory(in parent: URL) throws -> URL {
        let stage = parent.appendingPathComponent(".\(UUID()).partial", isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false)
        return stage
    }

    func commit(_ stage: URL, as destination: URL) throws {
        try flush(stage)
        guard renamex_np(stage.path, destination.path, UInt32(RENAME_EXCL)) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        try flushDirectory(destination.deletingLastPathComponent())
    }

    private func flush(_ url: URL) throws {
        let type = try url.resourceValues(forKeys: [.isRegularFileKey, .isDirectoryKey])
        if type.isDirectory == true {
            for child in try files.contentsOfDirectory(at: url, includingPropertiesForKeys: nil) {
                try flush(child)
            }
            try flushDirectory(url)
        } else {
            guard type.isRegularFile == true else { throw StoreError.invalidAudio }
            try sync(url, flags: O_RDONLY)
        }
    }

    func flushDirectory(_ url: URL) throws {
        try sync(url, flags: O_RDONLY | O_DIRECTORY)
    }

    private func sync(_ url: URL, flags: Int32) throws {
        let descriptor = open(url.path, flags)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        defer { close(descriptor) }
        guard fsync(descriptor) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }
}
