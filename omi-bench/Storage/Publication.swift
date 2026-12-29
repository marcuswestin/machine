import Foundation

public enum SyncStatus: String, Sendable {
    case pending, unverified, uploaded
}

// Serialize folder access separately from the BLE writer and model jobs.
actor PublicationQueue {
    static let shared = PublicationQueue()

    /// Publishes the active group revision IDs as one atomic manifest. The
    /// manifest is intentionally written only after every selected revision
    /// exists in iCloud, so readers never observe a pointer to missing work.
    func publishActiveGroups(_ store: RecordingStore, revisions: [UUID]) throws {
        let ordered = revisions
        guard store.selectedFolderName != nil else { return }
        try store.withFolder { folder in
            let groups = folder.appendingPathComponent("Groups", isDirectory: true)
            try store.files.createDirectory(at: groups, withIntermediateDirectories: true)
            let active = groups.appendingPathComponent("active.json")
            if let data = try? Data(contentsOf: active),
               let existing = try? JSONDecoder().decode([UUID].self, from: data), existing == ordered {
                return
            }
            let stage = groups.appendingPathComponent(".\(UUID()).partial")
            defer { try? store.files.removeItem(at: stage) }
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try encoder.encode(ordered).write(to: stage, options: .atomic)
            if store.files.fileExists(atPath: active.path) {
                _ = try store.files.replaceItemAt(active, withItemAt: stage)
            } else {
                try store.files.moveItem(at: stage, to: active)
            }
            try store.flushDirectory(groups)
        }
    }

    func sync(_ store: RecordingStore, only id: UUID? = nil) async throws -> [UUID: SyncStatus] {
        guard store.selectedFolderName != nil else { return [:] }
        var states = [UUID: SyncStatus]()
        var firstError: Error?
        let clips = try id.map { [try store.readRecording($0)] } ?? store.recordings()
        for (index, clip) in clips.enumerated() {
            // A full upload check can cover thousands of recordings. Yield to
            // newly committed audio and incoming transcripts between batches.
            if index.isMultiple(of: 8) { await Task.yield() }
            try Task.checkCancellation()
            guard !clip.source.hasPrefix("Synthetic · ") else { continue }
            do {
                let state = try store.status(clip)
                states[clip.id] = state == .pending ? try store.publish(clip) : state
            } catch { firstError = firstError ?? error }
        }
        if let firstError { throw firstError }
        return states
    }

    /// Imports a bounded set of completed Mac transcription runs from the
    /// shared folder. Missing or still-downloading remote folders are skipped
    /// so this pass never delays the phone's outgoing publication queue.
    @discardableResult
    func pullRemoteRuns(_ store: RecordingStore, recordings: [Recording], limit: Int = 24) throws -> Int {
        guard limit > 0, store.selectedFolderName != nil else { return 0 }
        let candidates = recordings
            .filter { !$0.source.hasPrefix("Synthetic · ") }
            .sorted { $0.created > $1.created }
            .prefix(limit)
        var imported = 0
        try store.withFolder(create: false) { folder in
            for clip in candidates {
                try Task.checkCancellation()
                do {
                    let remote = folder.appendingPathComponent(try store.relativePath(clip), isDirectory: true)
                    guard FileManager.default.fileExists(atPath: remote.path) else { continue }
                    imported += try store.importRemoteRuns(clip, from: remote)
                } catch is CancellationError {
                    throw CancellationError()
                } catch {
                    // iCloud can expose a partial directory or an offloaded
                    // file during the same scan. Leave it for the next pass.
                }
            }
        }
        return imported
    }

    // Resume an interrupted sweep after the last examined recording. Looking
    // up IDs first keeps a corrupt clip from blocking every later handoff.
    struct Handoff {
        var staged = 0
        var complete = false
    }

    func stagePending(_ store: RecordingStore, until deadline: Date) throws -> Handoff {
        var report = Handoff()
        guard store.selectedFolderName != nil, Date() < deadline else { return report }
        let cursor = store.root.appendingPathComponent(".publication-cursor")
        let last = try? String(contentsOf: cursor, encoding: .utf8)
        let ids = try store.children(store.root).compactMap { UUID(uuidString: $0.lastPathComponent) }
            .sorted { $0.uuidString < $1.uuidString }
        let start = ids.firstIndex { $0.uuidString > (last ?? "") } ?? 0
        var failure: Error?
        var examined = 0
        for id in ids[start...] + ids[..<start] {
            try Task.checkCancellation()
            guard Date() < deadline, store.selectedFolderName != nil else { break }
            do {
                let clip = try store.readRecording(id)
                if !clip.source.hasPrefix("Synthetic · "), try store.stageMissing(clip) {
                    report.staged += 1
                }
            } catch {
                failure = failure ?? error
            }
            examined += 1
        }
        if examined > 0 && examined < ids.count {
            let lastID = ids[(start + examined - 1) % ids.count]
            try lastID.uuidString.write(to: cursor, atomically: true, encoding: .utf8)
        }
        if let failure { throw failure }
        report.complete = examined == ids.count
        return report
    }

    func syncGroups(_ store: RecordingStore, groups: [SavedGroup]) throws -> [UUID: SyncStatus] {
        guard store.selectedFolderName != nil else { return [:] }
        var states = [UUID: SyncStatus]()
        var firstError: Error?
        for group in groups {
            try Task.checkCancellation()
            do {
                let ranges = Dictionary(grouping: group.draft.ranges, by: \.recordingID)
                let clips = try ranges.keys.map { try store.readRecording($0) }
                guard !clips.contains(where: { $0.source.hasPrefix("Synthetic · ") }) else { continue }
                let sources = try GroupStore(store).publicationFiles(for: group)
                states[group.revision] = try store.publishGroup(group.revision, sources: sources,
                                                                clips: clips, ranges: ranges)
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

    func withFolder<T>(create: Bool = true, _ action: (URL) throws -> T) throws -> T {
        guard selectedFolderName != nil else { throw StoreError.noFolder }
        if !customFolder {
            guard let container = files.url(forUbiquityContainerIdentifier: nil) else { throw StoreError.driveOffline }
            let documents = container.appendingPathComponent("Documents", isDirectory: true)
            if create { try files.createDirectory(at: documents, withIntermediateDirectories: true) }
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
                try copyRecording(recording, to: destination)
            }
        }
        return try status(recording)
    }

    fileprivate func stageMissing(_ recording: Recording) throws -> Bool {
        let path = try relativePath(recording)
        let local = directory(recording.id)
        let missing = try withFolder { folder in
            try missingFiles(local, at: folder.appendingPathComponent(path))
        }
        guard !missing.isEmpty else { return false }
        _ = try results(recording)
        try withFolder { folder in
            try coordinateExport(folder) { target in
                let destination = target.appendingPathComponent(path)
                for name in missing {
                    try Task.checkCancellation()
                    let output = destination.appendingPathComponent(name)
                    try files.createDirectory(at: output.deletingLastPathComponent(), withIntermediateDirectories: true)
                    try copyImmutable(local.appendingPathComponent(name), to: output)
                }
            }
        }
        return true
    }

    private func missingFiles(_ local: URL, at destination: URL) throws -> [String] {
        var missing = [String]()
        for item in try children(local) {
            let name = item.lastPathComponent
            let output = destination.appendingPathComponent(name)
            if !files.fileExists(atPath: output.path) {
                missing.append(name)
            } else if try item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory == true {
                missing += try missingFiles(item, at: output).map { name + "/" + $0 }
            }
        }
        return missing
    }

    private func copyRecording(_ recording: Recording, to destination: URL) throws {
        try files.createDirectory(at: destination, withIntermediateDirectories: true)
        for item in try children(directory(recording.id)) {
            try copyImmutable(item, to: destination.appendingPathComponent(item.lastPathComponent))
        }
    }

    private func copyImmutable(_ item: URL, to final: URL) throws {
        if files.fileExists(atPath: final.path) {
            guard files.contentsEqual(atPath: item.path, andPath: final.path) else { throw StoreError.conflict }
            return
        }
        // Commit a complete file or run directory under its stable name.
        let stage = final.deletingLastPathComponent().appendingPathComponent(".\(UUID()).partial")
        try files.copyItem(at: item, to: stage)
        guard files.contentsEqual(atPath: item.path, andPath: stage.path) else { throw StoreError.conflict }
        try files.moveItem(at: stage, to: final)
    }

    fileprivate func publishGroup(_ revisionID: UUID, sources: (revision: URL, insights: URL?),
                                  clips: [Recording], ranges: [UUID: [SourceRange]]) throws -> SyncStatus {
        var status = SyncStatus.uploaded
        try withFolder { folder in
            try coordinateExport(folder) { target in
                // A source can arrive before its transcript. Finish missing copies
                // inside the same coordination as the revision, even during upload.
                for clip in clips {
                    try Task.checkCancellation()
                    let runs = Set(try results(clip).filter { $0.failure == nil }.map(\.id))
                    guard let parts = ranges[clip.id], parts.allSatisfy({
                        $0.end <= clip.duration && ($0.runID.map(runs.contains) ?? true)
                    }) else { throw StoreError.invalidResult }
                    let destination = target.appendingPathComponent(try relativePath(clip))
                    let local = directory(clip.id)
                    let required = ["metadata.json", "audio.wav"] + Set(parts.compactMap(\.runID)).map(\.uuidString)
                    if required.allSatisfy({ files.fileExists(atPath: destination.appendingPathComponent($0).path) }) {
                        for name in required {
                            try copyImmutable(local.appendingPathComponent(name), to: destination.appendingPathComponent(name))
                        }
                    } else {
                        try copyRecording(clip, to: destination)
                    }
                }
                let destination = target.appendingPathComponent("Groups/\(revisionID)", isDirectory: true)
                try files.createDirectory(at: destination, withIntermediateDirectories: true)
                let revision = destination.appendingPathComponent("revision.json")
                try copyImmutable(sources.revision, to: revision)
                status = try uploadStatus(of: sources.revision, at: revision)
                if let insights = sources.insights {
                    let analysis = destination.appendingPathComponent("insights.json")
                    try copyImmutable(insights, to: analysis)
                    let uploaded = try uploadStatus(of: insights, at: analysis)
                    if status == .uploaded || uploaded == .pending { status = uploaded }
                }
            }
        }
        return status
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
