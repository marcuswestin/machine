import Foundation
import SwiftUI

/// Locates the iCloud Drive Documents directory used by the signed iPhone app.
/// The Mac app never assumes its own bundle identifier is the iCloud container.
enum MacDriveFolder {
    static let iosBundleKey = "OMI_IOS_BUNDLE_IDENTIFIER"

    static var defaultFolder: URL? {
        let bundle = UserDefaults.standard.string(forKey: iosBundleKey)
            ?? Bundle.main.object(forInfoDictionaryKey: iosBundleKey) as? String
        guard let bundle, !bundle.isEmpty else { return nil }
        return FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Mobile Documents")
            .appendingPathComponent("iCloud~" + bundle.replacingOccurrences(of: ".", with: "~"))
            .appendingPathComponent("Documents", isDirectory: true)
    }
}

@MainActor
final class MacWorker: ObservableObject {
    struct Activity: Codable, Identifiable, Equatable {
        let id: UUID
        let date: Date
        let message: String
    }

    private static let activityKey = "MacWorker.activities"
    private static let activityLimit = 200
    @Published private(set) var state = "Starting"
    @Published private(set) var detail = ""
    @Published private(set) var processed = 0
    private var totalProcessed = UserDefaults.standard.integer(forKey: "MacWorker.totalProcessed")
    @Published private(set) var pending = 0
    @Published private(set) var lastChecked: Date?
    @Published private(set) var modelStatus = "Checking model…"
    private let pairingSecret: String
    @Published private(set) var pairingCode = ""
    @Published private(set) var paired = UserDefaults.standard.bool(forKey: "MacLink.paired")
    @Published private(set) var activities: [Activity]
    @Published var folder: URL?

    private let store: RecordingStore
    private let engine = ParakeetEngine()
    private var loop: Task<Void, Never>?
    private var link: MacLinkServer?
    private var driveJobs: [(clip: Recording, folder: URL)] = []
    private var busy = false
    private var waitingForPhone = 0
    private var installing = false
    private var lastDriveScan = Date.distantPast
    private var lastLoggedModelStatus = ""

    init() throws {
        store = try RecordingStore(root: URL.applicationSupportDirectory.appendingPathComponent("Omi Bench Mac"))
        let defaults = UserDefaults.standard
        let secret = defaults.string(forKey: "MacLink.secret") ?? UUID().uuidString
        defaults.set(secret, forKey: "MacLink.secret")
        pairingSecret = secret
        folder = defaults.string(forKey: "MacLink.folder").map { URL(fileURLWithPath: $0) } ?? MacDriveFolder.defaultFolder
        activities = (try? JSONDecoder().decode([Activity].self, from: defaults.data(forKey: Self.activityKey) ?? Data())) ?? []
        activities.removeAll { $0.message == "iCloud scan found 0 pending recordings" }
        if !paired { newCode() }
        record("Mac app started")
    }

    private func newCode() {
        let previous = UserDefaults.standard.string(forKey: "MacLink.previousCode")
        repeat {
            pairingCode = String(format: "%06d", Int.random(in: 0...999999))
        } while pairingCode == previous
        UserDefaults.standard.set(pairingCode, forKey: "MacLink.previousCode")
    }

    func start() {
        guard loop == nil else { return }
        state = "Watching"
        record("Worker watching for iCloud audio")
        loop = Task { [weak self] in
            guard let self else { return }
            await SpeakerModel.cache.setForeground(true)
            while !Task.isCancelled {
                if !installing { modelStatus = await engine.status() }
                if modelStatus != lastLoggedModelStatus {
                    lastLoggedModelStatus = modelStatus
                    if modelStatus == "Download required" { record("Transcription model is not installed") }
                }
                if modelStatus == "Installed" {
                    if link == nil { startLink() }
                    await refresh()
                    if !busy && waitingForPhone == 0 && !driveJobs.isEmpty {
                        await processNext()
                        continue
                    }
                }
                try? await Task.sleep(for: .seconds(4))
            }
        }
    }

    func stop() {
        loop?.cancel()
        loop = nil
        link?.stop()
        link = nil
        state = "Stopped"
        record("Worker stopped")
    }

    func installModel() {
        guard !busy, !installing else { return }
        installing = true
        busy = true
        modelStatus = "Downloading model…"
        record("Model download started")
        Task { @MainActor in
            defer { busy = false; installing = false }
            do {
                try await engine.install()
                modelStatus = await engine.status()
                record("Transcription model installed")
            } catch {
                detail = "Model download: " + error.localizedDescription
                modelStatus = "Download required"
                record("Model download failed")
            }
        }
    }

    func chooseFolder(_ url: URL) {
        folder = url
        driveJobs.removeAll()
        pending = 0
        lastDriveScan = .distantPast
        lastChecked = nil
        UserDefaults.standard.set(url.path, forKey: "MacLink.folder")
        record("iCloud folder changed")
    }

    private func startLink() {
        do {
            let server = try MacLinkServer(secret: pairingSecret, setupCode: pairingCode, pairingChanged: { [weak self] paired in
                await self?.setPaired(paired)
            }, status: { [weak self] challenge in
                await self?.workerStatus(challenge)
            }) { [weak self] url, recording in
                guard let self else { throw CancellationError() }
                return try await self.receive(recording, audio: url)
            }
            try server.start(paired: paired)
            link = server
            record("Local network listener started")
        } catch { detail = "Wi‑Fi handoff unavailable: \(error.localizedDescription)"; record("Local network listener failed") }
    }

    private func workerStatus(_ challenge: UUID) -> MacWorkerStatus? {
        guard paired else { return nil }
        return MacWorkerStatus(activity: state, pending: pending, processed: totalProcessed, challenge: challenge)
    }

    private func completedJob() {
        processed += 1
        totalProcessed += 1
        UserDefaults.standard.set(totalProcessed, forKey: "MacWorker.totalProcessed")
    }

    private func setPaired(_ value: Bool) {
        guard paired != value else { return }
        paired = value
        if value {
            pairingCode = ""
        } else {
            newCode()
        }
        link?.advertise(paired: value, newCode: pairingCode)
        UserDefaults.standard.set(value, forKey: "MacLink.paired")
        record(value ? "iPhone pairing confirmed" : "iPhone pairing removed")
    }

    private func refresh() async {
        guard let folder, Date().timeIntervalSince(lastDriveScan) >= 20 else { return }
        lastDriveScan = Date()
        let store = self.store
        do {
            let jobs = try await Task.detached { try store.remoteJobs(in: folder) }.value
            guard self.folder == folder else { return }
            driveJobs = jobs
            pending = jobs.count
            lastChecked = Date()
            if !jobs.isEmpty {
                record("iCloud scan found \(jobs.count) pending recording\(jobs.count == 1 ? "" : "s")")
            }
        } catch {
            detail = "iCloud: \(error.localizedDescription)"
            record("iCloud scan failed")
        }
    }

    private func processNext() async {
        let job = driveJobs.removeFirst()
        pending = driveJobs.count
        busy = true
        state = "Transcribing from iCloud"
        defer { busy = false; state = "Watching" }
        let run: Transcript
        do {
            run = try await transcribe(recording: job.clip, audio: job.folder.appendingPathComponent("audio.wav"))
        } catch {
            let reason = (error as? ModelError)?.localizedDescription ?? (error as NSError).domain + " " + String((error as NSError).code)
            detail = reason
            record("Recognition failed · \(reason)")
            return
        }
        do {
            let store = self.store
            try await Task.detached { try store.publishRemote(run, for: job.clip, in: job.folder) }.value
            completedJob()
            detail = "Published to iCloud"
            record(run.failure.map { "\($0) Saved to iCloud" } ?? "iCloud transcription published")
        } catch {
            detail = "iCloud: \(error.localizedDescription)"
            let error = error as NSError
            record("iCloud write failed · \(error.domain) \(error.code)")
        }
    }

    private func receive(_ clip: Recording, audio: URL) async throws -> Transcript {
        waitingForPhone += 1
        defer { waitingForPhone -= 1 }
        while busy { try await Task.sleep(for: .milliseconds(100)) }
        busy = true
        state = "Transcribing from iPhone"
        defer { busy = false; state = "Watching" }
        let run = try await transcribe(recording: clip, audio: audio)
        completedJob()
        detail = "Sent to iPhone"
        record("iPhone handoff completed")
        return run
    }

    private func transcribe(recording: Recording, audio: URL) async throws -> Transcript {
        let started = ProcessInfo.processInfo.systemUptime
        let segments: [Segment]
        do { segments = try await engine.run(audio) }
        catch let error as ModelError where error == .noSpeech || error == .tooShort {
            return Transcript(recording: recording, engine: engine.name, version: engine.version,
                              elapsed: ProcessInfo.processInfo.systemUptime - started, segments: [],
                              failure: error.localizedDescription)
        }
        let run = Transcript(recording: recording, engine: engine.name, version: engine.version,
                             elapsed: ProcessInfo.processInfo.systemUptime - started, segments: segments)
        try run.validate(for: recording)
        return run
    }

    private func record(_ message: String) {
        activities.append(Activity(id: UUID(), date: Date(), message: message))
        if activities.count > Self.activityLimit {
            activities.removeFirst(activities.count - Self.activityLimit)
        }
        if let data = try? JSONEncoder().encode(activities) {
            UserDefaults.standard.set(data, forKey: Self.activityKey)
        }
    }
}
