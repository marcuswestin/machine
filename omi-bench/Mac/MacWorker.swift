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
    struct Completion: Codable, Identifiable {
        let date: Date
        let source: String
        var id: Date { date }
    }

    struct Activity: Codable, Identifiable, Equatable {
        let id: UUID
        let date: Date
        let message: String
    }

    private static let activityKey = "MacWorker.activities"
    private static let activityLimit = 200
    @Published private(set) var state = "Starting"
    @Published var processesBacklog = UserDefaults.standard.object(forKey: "MacWorker.backlog") as? Bool ?? true {
        didSet { UserDefaults.standard.set(processesBacklog, forKey: "MacWorker.backlog") }
    }
    @Published private(set) var detail = ""
    @Published private(set) var processed = 0
    @Published private(set) var totalProcessed = UserDefaults.standard.integer(forKey: "MacWorker.totalProcessed")
    @Published private(set) var completions: [Completion] = []
    @Published private(set) var library = RemoteLibrary.Snapshot()
    @Published private(set) var pendant: MacPendantStatus?
    @Published private(set) var phoneContact: Date?
    @Published private(set) var scanError: String?
    @Published var issue: String?
    @Published var playing: [SourceRange] = []
    @Published var analyzing: UUID?
    @Published var notes: [MacNote] = []
    @Published var analysisResults: [UUID: Insights] = [:]
    var playback: MacPlayback?
    let store: RecordingStore
    private let scanner = RemoteLibrary()
    var nextJob: Recording? { driveJobs.first?.clip }
    var connectionLabel: String {
        if !paired { return "Pairing required" }
        return phoneContact == nil ? "Paired · Awaiting contact" : "Connected over Wi-Fi"
    }
    @Published private(set) var pending = 0
    @Published private(set) var lastChecked: Date?
    @Published private(set) var modelStatus = "Checking model…"
    private let pairingSecret: String
    @Published private(set) var pairingCode = ""
    @Published private(set) var paired = UserDefaults.standard.bool(forKey: "MacLink.paired")
    @Published private(set) var activities: [Activity]
    @Published var folder: URL?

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
        completions = (try? JSONDecoder().decode([Completion].self, from: defaults.data(forKey: "MacWorker.completions") ?? Data())) ?? []
        loadNotes()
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
                if let phoneContact, Date().timeIntervalSince(phoneContact) > 45 {
                    self.phoneContact = nil
                    pendant = nil
                }
                if link == nil { startLink() }
                await refresh()
                if modelStatus == "Installed" {
                    if processesBacklog && !busy && waitingForPhone == 0 && !driveJobs.isEmpty {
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
        stopPlayback()
        library = .init()
        scanError = nil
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
            }, pendantChanged: { [weak self] status in
                await self?.updatePendant(status)
            }, execute: { [weak self] command in
                guard let self else { return .init(id: command.id, status: .failed, detail: "Mac unavailable") }
                return await self.execute(command)
            }, lookup: { [weak self] id in
                await self?.outcome(id) ?? .init(id: id, status: .unconfirmed, detail: "Result unavailable")
            }, recognize: { url, recording in
                let start = Date()
                let words = try await ParakeetEngine().commandWords(url)
                return Transcript(recording: recording, engine: "Parakeet", version: "Command",
                                  elapsed: Date().timeIntervalSince(start), segments: words)
            }) { [weak self] url, recording in
                guard let self else { throw CancellationError() }
                return try await self.receive(recording, audio: url)
            }
            try server.start(paired: paired, fixedPort: true)
            link = server
            record("Local network listener started")
        } catch { detail = "Wi‑Fi handoff unavailable: \(error.localizedDescription)"; record("Local network listener failed") }
    }

    private func updatePendant(_ status: MacPendantStatus) {
        guard paired else { return }
        pendant = status
    }

    private func workerStatus(_ challenge: UUID) -> MacWorkerStatus? {
        guard paired else { return nil }
        phoneContact = Date()
        return MacWorkerStatus(activity: state, pending: pending, processed: totalProcessed,
                               challenge: challenge, ready: !busy && modelStatus == "Installed")
    }

    private func completedJob(source: String) {
        completions.removeAll { Date().timeIntervalSince($0.date) > 86400 }
        completions.append(Completion(date: Date(), source: source))
        if let data = try? JSONEncoder().encode(completions) {
            UserDefaults.standard.set(data, forKey: "MacWorker.completions")
        }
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
            pendant = nil
            phoneContact = nil
            newCode()
        }
        link?.advertise(paired: value, newCode: pairingCode)
        UserDefaults.standard.set(value, forKey: "MacLink.paired")
        record(value ? "iPhone pairing confirmed" : "iPhone pairing removed")
    }

    func requestScan() { lastDriveScan = .distantPast }

    private func refresh() async {
        guard let folder, Date().timeIntervalSince(lastDriveScan) >= 20 else { return }
        lastDriveScan = Date()
        let store = self.store
        do {
            let snapshot = try await scanner.scan(store, in: folder)
            guard self.folder == folder else { return }
            library = snapshot
            driveJobs = snapshot.jobs
            pending = driveJobs.count
            scanError = nil
            lastChecked = Date()
            if pending > 0 {
                record("iCloud scan found \(pending) pending recording\(pending == 1 ? "" : "s")")
            }
        } catch {
            guard self.folder == folder, !Task.isCancelled else { return }
            if scanError == nil { record("iCloud scan failed") }
            scanError = "iCloud: \(error.localizedDescription)"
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
            completedJob(source: "iCloud")
            detail = "Published to iCloud"
            record(run.failure.map { "\($0) Saved to iCloud" } ?? "iCloud transcription published")
        } catch {
            detail = "iCloud: \(error.localizedDescription)"
            let error = error as NSError
            record("iCloud write failed · \(error.domain) \(error.code)")
        }
    }

    private func receive(_ clip: Recording, audio: URL) async throws -> Transcript {
        phoneContact = Date()
        waitingForPhone += 1
        defer { waitingForPhone -= 1 }
        while busy { try await Task.sleep(for: .milliseconds(100)) }
        busy = true
        state = "Transcribing from iPhone"
        defer { busy = false; state = "Watching" }
        let run = try await transcribe(recording: clip, audio: audio)
        completedJob(source: "Wi-Fi")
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

    func record(_ message: String) {
        activities.append(Activity(id: UUID(), date: Date(), message: message))
        if activities.count > Self.activityLimit {
            activities.removeFirst(activities.count - Self.activityLimit)
        }
        if let data = try? JSONEncoder().encode(activities) {
            UserDefaults.standard.set(data, forKey: Self.activityKey)
        }
    }
}
