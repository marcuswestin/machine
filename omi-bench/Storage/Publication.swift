import Foundation

public enum SyncStatus: String, Sendable {
    case pending, unverified, uploaded
}

// Serialize folder access separately from the BLE writer and model jobs.
actor PublicationQueue {
    static let shared = PublicationQueue()

    func sync(_ store: RecordingStore, only id: UUID? = nil) throws -> [UUID: SyncStatus] {
        guard store.selectedFolderName != nil else { return [:] }
        var states = [UUID: SyncStatus]()
        var firstError: Error?
        for clip in try store.recordings() where id == nil || clip.id == id {
            guard !clip.source.hasPrefix("Synthetic · ") else { continue }
            do {
                let state = try store.status(clip)
                states[clip.id] = state == .pending ? try store.publish(clip) : state
            } catch { firstError = firstError ?? error }
        }
        if let firstError { throw firstError }
        return states
    }
}

extension RecordingStore {
    // An older manual export bookmark never grants automatic publication.
    private var bookmark: URL { root.appendingPathComponent(".machine.bookmark") }
    private var folderName: String { "Omi Recordings" }

    private var paused: URL { root.appendingPathComponent(".publishing-paused") }
    var customFolder: Bool { files.fileExists(atPath: bookmark.path) }
    var defaultDriveEnabled: Bool {
        #if os(iOS) && !targetEnvironment(simulator)
        return !files.fileExists(atPath: paused.path)
        #else
        return false
        #endif
    }

    public var selectedFolderName: String? { customFolder || defaultDriveEnabled ? folderName : nil }

    func useDefaultDrive() throws {
        if customFolder { try files.removeItem(at: bookmark) }
        if files.fileExists(atPath: paused.path) { try files.removeItem(at: paused) }
    }

    public func selectFolder(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #if os(iOS)
        guard scoped else { throw StoreError.accessDenied }
        guard url.lastPathComponent == "machine" || url.lastPathComponent == folderName,
              try url.resourceValues(forKeys: [.isUbiquitousItemKey]).isUbiquitousItem == true else {
            throw StoreError.noFolder
        }
        #endif
        let data = try url.bookmarkData(options: .minimalBookmark)
        try coordinatedFolder(url) { _ in }
        try data.write(to: bookmark, options: .atomic)
    }

    func stopPublishing() throws {
        try Data().write(to: paused, options: .atomic)
        if customFolder { try files.removeItem(at: bookmark) }
    }

    // Freeze the local wall-clock path once so travel and DST cannot fork a recording.
    func relativePath(_ recording: Recording) throws -> String {
        let local = directory(recording.id)
        let stamp = local.appendingPathComponent(".export-date")
        let value: String
        if files.fileExists(atPath: stamp.path) {
            value = try String(contentsOf: stamp, encoding: .utf8)
        } else {
            var date = recording.created
            let first = local.appendingPathComponent("raw/00000000000000000000")
            if recording.source == "Omi pendant" {
                let receipt = try JSONDecoder().decode(Receipt.self, from: Data(contentsOf: first.appendingPathComponent("index.json")))
                if receipt.start == nil {
                    let log = try JSONDecoder().decode(LiveLog.self, from: Data(contentsOf: first.appendingPathComponent("packets.bin")))
                    date = log.packets.first?.received ?? date
                } else if let seconds = receipt.timestamps.first, seconds >= 1_700_000_000, seconds < 0x80000000 {
                    // The high bit marks elapsed uptime instead of an RTC date.
                    date = Date(timeIntervalSince1970: Double(seconds))
                }
            }
            let format = DateFormatter()
            format.locale = Locale(identifier: "en_US_POSIX")
            format.timeZone = .current
            format.dateFormat = "yyyy-MM-dd/HH-mm-ss"
            value = format.string(from: date)
            try value.write(to: stamp, atomically: true, encoding: .utf8)
        }
        guard value.wholeMatch(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}\/[0-9]{2}-[0-9]{2}-[0-9]{2}/#) != nil
        else { throw StoreError.conflict }
        return value + " · " + recording.id.uuidString
    }

    private func withFolder<T>(_ action: (URL) throws -> T) throws -> T {
        guard selectedFolderName != nil else { throw StoreError.noFolder }
        if !customFolder {
            guard let container = files.url(forUbiquityContainerIdentifier: nil) else { throw StoreError.driveOffline }
            let documents = container.appendingPathComponent("Documents", isDirectory: true)
            try files.createDirectory(at: documents, withIntermediateDirectories: true)
            return try action(documents)
        }
        var stale = false
        let url = try URL(resolvingBookmarkData: Data(contentsOf: bookmark),
                          options: .withoutUI, bookmarkDataIsStale: &stale)
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        #if os(iOS)
        guard scoped else { throw StoreError.accessDenied }
        #endif
        guard !stale else { throw StoreError.accessDenied }
        let folder = url.lastPathComponent == folderName ? url : url.appendingPathComponent(folderName)
        return try action(folder)
    }

    private func coordinatedFolder(_ selected: URL, _ action: (URL) throws -> Void) throws {
        try coordinateExport(selected) { url in
            let folder = url.lastPathComponent == folderName ? url : url.appendingPathComponent(folderName)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            try action(folder)
        }
    }

    private func coordinateExport(_ folder: URL, _ action: (URL) throws -> Void) throws {
        var error: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: folder, options: [], error: &error) { url in
            result = Result { try action(url) }
        }
        if let error { throw error }
        guard let result else { throw StoreError.accessDenied }
        try result.get()
    }

    public func publish(_ recording: Recording) throws -> SyncStatus {
        _ = try results(recording)
        let path = try relativePath(recording)
        try withFolder { folder in
            try coordinateExport(folder) { target in
                let destination = target.appendingPathComponent(path, isDirectory: true)
                try files.createDirectory(at: destination, withIntermediateDirectories: true)
                for item in try children(directory(recording.id)) {
                    let final = destination.appendingPathComponent(item.lastPathComponent)
                    if files.fileExists(atPath: final.path) {
                        guard files.contentsEqual(atPath: item.path, andPath: final.path) else {
                            throw StoreError.conflict
                        }
                        continue
                    }
                    // Commit a complete file or run directory under its stable name.
                    let stage = destination.appendingPathComponent(".\(UUID()).partial")
                    try files.copyItem(at: item, to: stage)
                    guard files.contentsEqual(atPath: item.path, andPath: stage.path) else {
                        throw StoreError.conflict
                    }
                    try files.moveItem(at: stage, to: final)
                }
            }
        }
        return try status(recording)
    }

    public func status(_ recording: Recording) throws -> SyncStatus {
        try withFolder { folder in
            let destination = folder.appendingPathComponent(try relativePath(recording))
            return try uploadStatus(of: directory(recording.id), at: destination)
        }
    }

    private func uploadStatus(of source: URL, at destination: URL) throws -> SyncStatus {
        guard files.fileExists(atPath: destination.path) else { return .pending }
        if try source.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
            var status = SyncStatus.uploaded
            for item in try children(source) {
                let child = destination.appendingPathComponent(item.lastPathComponent)
                switch try uploadStatus(of: item, at: child) {
                case .pending: return .pending
                case .unverified: status = .unverified
                case .uploaded: break
                }
            }
            return status
        }
        let values = try destination.resourceValues(forKeys: [
            .isUbiquitousItemKey, .ubiquitousItemIsUploadedKey, .ubiquitousItemUploadingErrorKey,
            .ubiquitousItemHasUnresolvedConflictsKey
        ])
        if let error = values.ubiquitousItemUploadingError { throw error }
        if values.ubiquitousItemHasUnresolvedConflicts == true { throw StoreError.conflict }
        guard values.isUbiquitousItem == true, let uploaded = values.ubiquitousItemIsUploaded else {
            return .unverified
        }
        return uploaded ? .uploaded : .pending
    }
}
