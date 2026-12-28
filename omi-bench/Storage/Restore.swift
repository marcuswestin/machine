import Foundation

extension PublicationQueue {
    func restore(_ store: RecordingStore) async throws -> Int {
        try await restoreBatch { count in
            try store.withFolder(create: false) { folder in
                let copies = try store.backups(in: folder)
                var firstError: Error?
                var downloading = false
                for (id, copy) in copies {
                    try Task.checkCancellation()
                    do {
                        if try store.restore(id, from: copy) { count += 1 }
                    } catch StoreError.driveOffline {
                        downloading = true
                    } catch { firstError = firstError ?? error }
                }
                if let firstError { throw firstError }
                if downloading { throw StoreError.driveOffline }
            }
        }
    }

    // Release the security scope and file coordination before waiting. Each
    // pass skips committed UUIDs, so a partial pass only counts new clips.
    func restoreBatch(_ pass: (inout Int) throws -> Void) async throws -> Int {
        var count = 0
        var retries = 3
        while true {
            try Task.checkCancellation()
            do {
                try pass(&count)
                return count
            } catch StoreError.driveOffline where retries > 0 {
                retries -= 1
                try await Task.sleep(for: .seconds(1))
            }
        }
    }
}

private extension RecordingStore {
    func read<T>(_ url: URL, _ action: (URL) throws -> T) throws -> T {
        var error: NSError?
        var result: Result<T, Error>?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: &error) { input in
            result = Result { try action(input) }
        }
        if let error { throw error }
        guard let result else { throw StoreError.accessDenied }
        return try result.get()
    }

    func requireAvailable(_ url: URL, directory: Bool) throws {
        let values = try url.resourceValues(forKeys: [
            .isSymbolicLinkKey, .isDirectoryKey, .isRegularFileKey, .isUbiquitousItemKey,
            .ubiquitousItemDownloadingStatusKey, .ubiquitousItemHasUnresolvedConflictsKey
        ])
        guard values.isSymbolicLink != true, values.ubiquitousItemHasUnresolvedConflicts != true
        else { throw StoreError.conflict }
        if values.isUbiquitousItem == true, let status = values.ubiquitousItemDownloadingStatus,
           status != .current {
            try files.startDownloadingUbiquitousItem(at: url)
            throw StoreError.driveOffline
        }
        guard (directory ? values.isDirectory : values.isRegularFile) == true else {
            throw StoreError.invalidAudio
        }
    }

    func entries(_ folder: URL) throws -> [URL] {
        try requireAvailable(folder, directory: true)
        let items = try files.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        // File providers can surface an offloaded file as .<name>.icloud.
        for item in items where item.lastPathComponent.hasPrefix(".") && item.pathExtension == "icloud" {
            let name = item.deletingPathExtension().lastPathComponent.dropFirst()
            guard !name.isEmpty, name != ".", name != ".." else { throw StoreError.invalidAudio }
            try files.startDownloadingUbiquitousItem(at: folder.appendingPathComponent(String(name)))
            throw StoreError.driveOffline
        }
        return items.filter { !$0.lastPathComponent.hasPrefix(".") }
    }

    func backups(in folder: URL) throws -> [UUID: URL] {
        try read(folder) { root in
            var copies = [UUID: URL]()
            for day in try entries(root) where day.lastPathComponent.wholeMatch(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}/#) != nil {
                for item in try entries(day) {
                    let name = item.lastPathComponent
                    guard name.wholeMatch(of: #/[0-9]{2}-[0-9]{2}-[0-9]{2} · [0-9A-F-]{36}/#) != nil,
                          let id = UUID(uuidString: String(name.suffix(36))) else { continue }
                    guard copies.updateValue(item, forKey: id) == nil else { throw StoreError.conflict }
                }
            }
            return copies
        }
    }

    func restore(_ id: UUID, from copy: URL) throws -> Bool {
        let destination = directory(id)
        if files.fileExists(atPath: destination.path) {
            _ = try readRecording(id)
            return false
        }
        let work = try stagingDirectory(in: root)
        defer { try? files.removeItem(at: work) }
        let stage = work.appendingPathComponent("recording", isDirectory: true)
        try files.createDirectory(at: stage, withIntermediateDirectories: false)
        let source = try read(copy) { folder -> (Recording, URL)? in
            let items = try entries(folder)
            let metadata = folder.appendingPathComponent("metadata.json")
            try copyFile(metadata, into: stage)
            let clip = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: stage.appendingPathComponent("metadata.json")))
            guard clip.id == id, !clip.source.isEmpty, clip.duration.isFinite, clip.duration > 0,
                  clip.created.timeIntervalSinceReferenceDate.isFinite else { throw StoreError.invalidAudio }
            guard !clip.source.hasPrefix("Synthetic · ") else { return nil }
            let originals = items.filter {
                $0.lastPathComponent == "original" || $0.lastPathComponent.hasPrefix("original.")
            }
            guard originals.count == 1, let original = originals.first else { throw StoreError.invalidAudio }
            try copyFile(original, into: stage)
            try copyFile(folder.appendingPathComponent("audio.wav"), into: stage)
            if let source = items.first(where: { $0.lastPathComponent == "source.json" }) {
                try copyFile(source, into: stage)
                _ = try JSONSerialization.jsonObject(with: Data(contentsOf: stage.appendingPathComponent("source.json")))
            }
            if let raw = items.first(where: { $0.lastPathComponent == "raw" }) {
                try copyPackets(raw, into: work.appendingPathComponent(id.uuidString))
            } else if clip.source == "Omi pendant" {
                throw StoreError.invalidAudio
            }
            return (clip, stage.appendingPathComponent(original.lastPathComponent))
        }
        guard let (clip, original) = source else { return false }
        let audio = stage.appendingPathComponent("audio.wav")
        let check = work.appendingPathComponent("normalized.wav")
        guard try normalizeAudio(from: original, to: check) == clip.duration,
              files.contentsEqual(atPath: audio.path, andPath: check.path) else { throw StoreError.invalidAudio }
        let spool = Spool(store: try RecordingStore(root: work))
        if files.fileExists(atPath: spool.raw(id).path) {
            // Rendering re-hashes every receipt and checks sequence continuity.
            guard let rendered = try spool.render(id),
                  files.contentsEqual(atPath: rendered.path, andPath: original.path) else { throw StoreError.invalidAudio }
            try files.moveItem(at: spool.raw(id), to: stage.appendingPathComponent("raw"))
        }
        // Publication omits hidden files. Reconstruct the frozen wall clock
        // from the backup path, independent of this phone's current time zone.
        let stamp = copy.deletingLastPathComponent().lastPathComponent + "/" + copy.lastPathComponent.prefix(8)
        try Data(stamp.utf8).write(to: stage.appendingPathComponent(".export-date"))
        try Task.checkCancellation()
        try commit(stage, as: destination)
        // The caller reloads once after the batch. Live import notifications
        // would also enqueue publication for each restored clip.
        return true
    }

    func copyFile(_ item: URL, into folder: URL) throws {
        try requireAvailable(item, directory: false)
        let target = folder.appendingPathComponent(item.lastPathComponent)
        try files.copyItem(at: item, to: target)
        guard files.contentsEqual(atPath: item.path, andPath: target.path) else { throw StoreError.invalidAudio }
    }

    func copyPackets(_ raw: URL, into destination: URL) throws {
        let chunks = try entries(raw).sorted { $0.lastPathComponent < $1.lastPathComponent }
        guard !chunks.isEmpty else { throw StoreError.invalidAudio }
        for (index, chunk) in chunks.enumerated() {
            try Task.checkCancellation()
            guard chunk.lastPathComponent == String(format: "%020llu", UInt64(index)) else { throw StoreError.invalidAudio }
            try requireAvailable(chunk, directory: true)
            let folder = destination.appendingPathComponent(chunk.lastPathComponent)
            try files.createDirectory(at: folder, withIntermediateDirectories: true)
            for name in ["index.json", "packets.bin"] {
                try copyFile(chunk.appendingPathComponent(name), into: folder)
            }
        }
    }
}
