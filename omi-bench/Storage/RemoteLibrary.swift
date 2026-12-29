import Foundation
import AVFoundation

/// A read-only view of the iCloud export. It deliberately owns no persistent
/// state: a later scan can safely observe a partially uploaded export.
actor RemoteLibrary {
    private struct IgnoredSynthetic: Error {}
    struct Clip: Identifiable, Sendable {
        let clip: Recording
        let folder: URL
        let date: Date
        let runs: [Transcript]
        let comment: CommentLink?

        var id: UUID { clip.id }
        var run: Transcript? { runs.first { $0.failure == nil } }
    }

    struct Snapshot: Sendable {
        var recordings: [Clip]
        var groups: [SavedGroup]
        var jobs: [(clip: Recording, folder: URL)]
        var unavailable: Int

        init(recordings: [Clip] = [], groups: [SavedGroup] = [],
             jobs: [(clip: Recording, folder: URL)] = [], unavailable: Int = 0) {
            self.recordings = recordings
            self.groups = groups
            self.jobs = jobs
            self.unavailable = unavailable
        }
    }

    private struct CachedClip {
        let signature: String
        let clip: Clip
    }

    private var cache: [String: CachedClip] = [:]

    /// Scans metadata and transcript sidecars first. Audio is opened only for
    /// a clip with no successful run, when it is eligible for transcription.
    func scan(_ store: RecordingStore, in folder: URL) throws -> Snapshot {
        try store.remoteLibraryDirectory(folder)
        var snapshot = Snapshot()
        var paths = Set<String>()
        let days = try store.children(folder).filter {
            $0.lastPathComponent.wholeMatch(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}/#) != nil
        }.sorted { $0.lastPathComponent > $1.lastPathComponent }

        for day in days {
            guard let entries = try? store.children(day) else { snapshot.unavailable += 1; continue }
            for entry in entries {
                try Task.checkCancellation()
                let key = entry.path
                paths.insert(key)
                do {
                    let clip = try cachedClip(store, at: entry)
                    snapshot.recordings.append(clip)
                    // Failed/no-speech runs are still completed runs. They are
                    // never requeued here; only an entirely unprocessed clip
                    // can become a Mac job.
                    if clip.runs.isEmpty && isReadyAudio(store, clip: clip.clip, folder: entry) {
                        snapshot.jobs.append((clip: clip.clip, folder: entry))
                    }
                } catch is CancellationError { throw CancellationError() }
                catch StoreError.driveOffline { snapshot.unavailable += 1 }
                catch StoreError.conflict { snapshot.unavailable += 1 }
                catch is IgnoredSynthetic { }
                catch { snapshot.unavailable += 1 }
            }
        }
        cache = cache.filter { paths.contains($0.key) }
        snapshot.groups = try scanGroups(store, in: folder, unavailable: &snapshot.unavailable)
        snapshot.recordings.sort { $0.date > $1.date }
        snapshot.jobs.sort { $0.folder.path > $1.folder.path }
        return snapshot
    }

    private func cachedClip(_ store: RecordingStore, at folder: URL) throws -> Clip {
        let signature = try signature(of: store, folder: folder)
        if let cached = cache[folder.path], cached.signature == signature { return cached.clip }
        let recording = try store.remoteLibraryRecording(folder)
        guard !recording.source.hasPrefix("Synthetic · ") else { throw IgnoredSynthetic() }
        let runs = try store.remoteLibraryRuns(recording, in: folder).sorted { $0.created < $1.created }
        var comment: CommentLink?
        if recording.source == "Comment" {
            let source = folder.appendingPathComponent("source.json")
            if (try? store.remoteLibraryFile(source)) != nil, let data = try? Data(contentsOf: source) {
                comment = try? JSONDecoder().decode(CommentLink.self, from: data)
            }
        }
        let value = Clip(clip: recording, folder: folder, date: captureDate(folder, fallback: recording.created),
                         runs: runs, comment: comment)
        cache[folder.path] = CachedClip(signature: signature, clip: value)
        return value
    }

    private func signature(of store: RecordingStore, folder: URL) throws -> String {
        let metadata = folder.appendingPathComponent("metadata.json")
        try store.remoteLibraryFile(metadata)
        var parts = [fileSignature(metadata)]
        for child in try store.children(folder) where UUID(uuidString: child.lastPathComponent) != nil {
            parts.append(child.lastPathComponent)
            let json = child.appendingPathComponent("transcript.json")
            let markdown = child.appendingPathComponent("transcript.md")
            if (try? store.remoteLibraryFile(json)) != nil { parts.append(fileSignature(json)) }
            if (try? store.remoteLibraryFile(markdown)) != nil { parts.append(fileSignature(markdown)) }
        }
        return parts.sorted().joined(separator: "|")
    }

    private func fileSignature(_ url: URL) -> String {
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
        return "\(url.lastPathComponent):\(values?.fileSize ?? 0):\(values?.contentModificationDate?.timeIntervalSince1970 ?? 0)"
    }

    private func captureDate(_ folder: URL, fallback: Date) -> Date {
        let day = folder.deletingLastPathComponent().lastPathComponent
        let time = folder.lastPathComponent.split(separator: " ").first.map(String.init) ?? folder.lastPathComponent
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd/HH-mm-ss"
        return formatter.date(from: "\(day)/\(time)") ?? fallback
    }

    private func isReadyAudio(_ store: RecordingStore, clip: Recording, folder: URL) -> Bool {
        let audio = folder.appendingPathComponent("audio.wav")
        guard (try? store.remoteLibraryFile(audio)) != nil,
              let file = try? AVAudioFile(forReading: audio), file.fileFormat.sampleRate == 16_000,
              file.fileFormat.channelCount == 1 else { return false }
        return abs(Double(file.length) / 16_000 - clip.duration) < 0.001
    }

    private func scanGroups(_ store: RecordingStore, in folder: URL, unavailable: inout Int) throws -> [SavedGroup] {
        let root = folder.appendingPathComponent("Groups", isDirectory: true)
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        do { try store.remoteLibraryDirectory(root) }
        catch StoreError.driveOffline { unavailable += 1; return [] }
        catch { return [] }
        let entries = (try? store.children(root)) ?? []
        let activeURL = root.appendingPathComponent("active.json")
        var active: [UUID]?
        if FileManager.default.fileExists(atPath: activeURL.path) {
            try? store.remoteLibraryFile(activeURL)
            if let data = try? Data(contentsOf: activeURL) { active = try? JSONDecoder().decode([UUID].self, from: data) }
        }
        var found = [UUID: (group: SavedGroup, modified: Date)]()
        let wanted = active.map { Set($0) }
        for entry in entries where entry.lastPathComponent != "active.json" {
            guard let revisionID = UUID(uuidString: entry.lastPathComponent) else { continue }
            if let wanted, !wanted.contains(revisionID) { continue }
            do {
                try store.remoteLibraryDirectory(entry)
                let revisionURL = entry.appendingPathComponent("revision.json")
                try store.remoteLibraryFile(revisionURL)
                let revision = try JSONDecoder().decode(GroupStore.Revision.self, from: Data(contentsOf: revisionURL))
                try revision.draft.validate()
                let insightsURL = entry.appendingPathComponent("insights.json")
                var insights: Insights?
                if FileManager.default.fileExists(atPath: insightsURL.path) {
                    try store.remoteLibraryFile(insightsURL)
                    let saved = try JSONDecoder().decode(Insights.self, from: Data(contentsOf: insightsURL))
                    try saved.validate(duration: revision.draft.duration)
                    insights = saved
                }
                guard revision.revision == revisionID else { throw StoreError.conflict }
                let group = SavedGroup(id: revision.id, revision: revision.revision,
                                       draft: revision.draft, insights: insights)
                let modified = (try? revisionURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast
                let key = active == nil ? group.id : revisionID
                if found[key] == nil || found[key]!.modified < modified { found[key] = (group, modified) }
            } catch StoreError.driveOffline { unavailable += 1 }
            catch { /* retain valid revisions even if an older export is corrupt */ }
        }
        if let active {
            let groups = active.compactMap { found[$0]?.group }
            unavailable += active.count - groups.count
            return groups
        }
        return found.values.sorted { $0.modified > $1.modified }.map(\.group)
    }
}
