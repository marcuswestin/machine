import Foundation
import AVFoundation

extension RecordingStore {
    // These small adapters keep the library scanner on the same validation
    // path as the transcription worker without exposing its implementation
    // details to the UI layer.
    func remoteLibraryRecording(_ folder: URL) throws -> Recording {
        try remoteRecording(folder)
    }

    func remoteLibraryRuns(_ clip: Recording, in folder: URL) throws -> [Transcript] {
        try remoteRuns(clip, in: folder)
    }

    func remoteLibraryFile(_ url: URL) throws {
        try requireRemoteFile(url)
    }

    func remoteLibraryDirectory(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey,
                .ubiquitousItemDownloadingStatusKey, .ubiquitousItemHasUnresolvedConflictsKey])
        guard values.isDirectory == true, values.isSymbolicLink != true,
              values.ubiquitousItemHasUnresolvedConflicts != true else { throw StoreError.conflict }
        if let status = values.ubiquitousItemDownloadingStatus, status != .current {
            try files.startDownloadingUbiquitousItem(at: url)
            throw StoreError.driveOffline
        }
    }

    // Drive can deliver a directory before its audio or transcript. Only a
    // complete, validated run makes a recording ineligible for transcription.
    func remoteJobs(in folder: URL) throws -> [(clip: Recording, folder: URL)] {
        var jobs: [(clip: Recording, folder: URL)] = []
        for day in try children(folder) where day.lastPathComponent.wholeMatch(of: #/[0-9]{4}-[0-9]{2}-[0-9]{2}/#) != nil {
            try Task.checkCancellation()
            guard let entries = try? children(day) else { continue }
            for entry in entries {
                try Task.checkCancellation()
                guard let clip = try? remoteRecording(entry), !clip.source.hasPrefix("Synthetic · "),
                      let runs = try? remoteRuns(clip, in: entry), runs.isEmpty else { continue }
                let audio = entry.appendingPathComponent("audio.wav")
                guard (try? requireRemoteFile(audio)) != nil, let file = try? AVAudioFile(forReading: audio),
                      file.fileFormat.sampleRate == 16_000, file.fileFormat.channelCount == 1,
                      abs(Double(file.length) / 16_000 - clip.duration) < 0.001 else { continue }
                jobs.append((clip, entry))
            }
        }
        return jobs.sorted { $0.folder.path > $1.folder.path }
    }

    private func requireRemoteFile(_ url: URL) throws {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey,
                .ubiquitousItemDownloadingStatusKey, .ubiquitousItemHasUnresolvedConflictsKey])
        guard values.isRegularFile == true, values.isSymbolicLink != true,
              values.ubiquitousItemHasUnresolvedConflicts != true else { throw StoreError.conflict }
        if let status = values.ubiquitousItemDownloadingStatus, status != .current {
            try files.startDownloadingUbiquitousItem(at: url)
            throw StoreError.driveOffline
        }
    }

    private func remoteRecording(_ folder: URL) throws -> Recording {
        let url = folder.appendingPathComponent("metadata.json")
        try requireRemoteFile(url)
        let clip = try JSONDecoder().decode(Recording.self, from: Data(contentsOf: url))
        guard folder.lastPathComponent.hasSuffix(clip.id.uuidString), clip.duration.isFinite,
              clip.duration > 0, !clip.source.isEmpty else { throw StoreError.invalidAudio }
        return clip
    }

    private func remoteRuns(_ clip: Recording, in folder: URL) throws -> [Transcript] {
        try children(folder).compactMap { entry in
            guard UUID(uuidString: entry.lastPathComponent) != nil else { return nil }
            try requireRemoteFile(entry.appendingPathComponent("transcript.json"))
            try requireRemoteFile(entry.appendingPathComponent("transcript.md"))
            return try readResult(entry, for: clip)
        }
    }

    func publishRemote(_ run: Transcript, for clip: Recording, in folder: URL) throws {
        try run.validate(for: clip)
        var error: NSError?
        var result: Result<Void, Error>?
        NSFileCoordinator().coordinate(writingItemAt: folder, options: [], error: &error) { target in
            result = Result {
                guard try remoteRecording(target) == clip else { throw StoreError.conflict }
                let runs = try remoteRuns(clip, in: target)
                if runs.contains(run) { return }
                guard runs.isEmpty else { throw StoreError.conflict }
                let stage = try stagingDirectory(in: target)
                defer { try? files.removeItem(at: stage) }
                try encode(run, to: stage.appendingPathComponent("transcript.json"))
                try Data(run.markdown.utf8).write(to: stage.appendingPathComponent("transcript.md"))
                try Task.checkCancellation()
                try commit(stage, as: target.appendingPathComponent(run.id.uuidString))
            }
        }
        if let error { throw error }
        guard let result else { throw StoreError.driveOffline }
        try result.get()
    }

    @discardableResult
    func importRemoteRuns(_ clip: Recording, from folder: URL) throws -> Int {
        guard try remoteRecording(folder) == clip else { throw StoreError.conflict }
        let local = try results(clip)
        let runs = try remoteRuns(clip, in: folder).filter { !local.contains($0) }
        guard !runs.isEmpty else { return 0 }
        let audio = folder.appendingPathComponent("audio.wav")
        try requireRemoteFile(audio)
        guard files.contentsEqual(atPath: audio.path, andPath: wav(clip).path) else { throw StoreError.conflict }
        for run in runs { try save(run) }
        return runs.count
    }
}
