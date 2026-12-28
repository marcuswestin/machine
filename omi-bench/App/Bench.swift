import Foundation
import SwiftUI
import UserNotifications

@MainActor
final class ModelProgress: ObservableObject {
    enum Job: Equatable {
        case transcription(UUID)
        case review(Set<UUID>)
        case summary(UUID)
    }

    struct Update: Equatable {
        let job: Job
        let percent: Int
    }

    @Published private(set) var update: Update?
    private var token: UUID?

    func begin(_ job: Job? = nil) -> UUID {
        let id = UUID()
        token = id
        update = job.map { Update(job: $0, percent: 0) }
        return id
    }

    func report(_ job: Job, percent: Int, token: UUID) {
        guard self.token == token else { return }
        let next = Update(job: job, percent: min(100, max(0, percent)))
        if update != next { update = next }
    }

    func finish(_ token: UUID) {
        guard self.token == token else { return }
        self.token = nil
        update = nil
    }
}

@MainActor
final class Bench: ObservableObject {
    let progress = ModelProgress()
    @Published var locale = "en-US"
    @Published var selected = Set<String>()
    @Published var statuses = [String: String]()
    @Published var work: String?
    @Published var issue: String?
    private(set) var analysisFailure: String?
    @Published var revision = 0
    private var job: Task<Void, Never>?
    var engines: [any LocalEngine] { [ParakeetEngine(), AppleEngine(locale: locale)] }

    func refresh() async {
        let current = locale
        for engine in engines {
            let state = await engine.status()
            guard current == locale else { return }
            statuses[engine.name] = state
            if state != "Installed" { selected.remove(engine.name) }
        }
    }

    func install(_ engine: any LocalEngine) {
        guard job == nil else { return }
        issue = nil
        work = "Installing \(engine.name)"
        job = Task {
            do { try await engine.install() }
            catch { issue = error.localizedDescription }
            await refresh()
            work = nil
            job = nil
            revision += 1
        }
    }

    func cancel() {
        guard let job else { return }
        job.cancel()
        work = "Stopping after the current operation…"
    }

    func sendToMac(_ recording: Recording, store: RecordingStore, client: MacLinkClient,
                   completed: @escaping (Bool) -> Void) {
        guard job == nil else { return }
        work = "Transcribing on Mac"
        issue = nil
        job = Task {
            defer { work = nil; job = nil; revision += 1 }
            do {
                let run = try await client.transcribe(recording, audio: store.wav(recording))
                try Task.checkCancellation()
                try await Task.detached { try store.save(run) }.value
                completed(true)
            } catch {
                if !Task.isCancelled { completed(false) }
            }
        }
    }

    func start(_ recording: Recording, store: RecordingStore, remaining: [String]? = nil, voices: Int = 0) {
        guard job == nil else { return }
        let names = remaining.map(Set.init) ?? selected
        let count = voices > 0 ? voices : nil
        let configured: [any LocalEngine] = [ParakeetEngine(count: count), AppleEngine(locale: locale, count: count)]
        let queue = configured.filter { names.contains($0.name) && statuses[$0.name] == "Installed" }
        guard queue.count == names.count, !queue.isEmpty else {
            issue = "Check the language and installed models before resuming."
            return
        }
        issue = nil
        let key = recording.id.uuidString
        let settings = UserDefaults.standard
        settings.set(locale, forKey: key + ".locale")
        settings.set(voices, forKey: key + ".voices")
        settings.set(queue.map(\.name), forKey: key)
        work = "Preparing audio"
        let token = progress.begin()
        job = Task {
            defer { progress.finish(token); work = nil; job = nil; revision += 1 }
            for (index, engine) in queue.enumerated() {
                if Task.isCancelled { return }
                work = "\(index + 1) of \(queue.count) · \(engine.name)"
                let start = ProcessInfo.processInfo.systemUptime
                func result(_ segments: [Segment], _ failure: String?) -> Transcript {
                    let thermal: String
                    switch ProcessInfo.processInfo.thermalState {
                    case .nominal: thermal = "nominal"
                    case .fair: thermal = "fair"
                    case .serious: thermal = "serious"
                    case .critical: thermal = "critical"
                    @unknown default: thermal = "unknown"
                    }
                    return Transcript(recording: recording, engine: engine.name, version: engine.version,
                                      elapsed: ProcessInfo.processInfo.systemUptime - start, segments: segments,
                                      failure: failure, thermal: thermal, memoryBytes: Self.footprint())
                }
                do {
                    let run: Transcript
                    do {
                        let url = store.wav(recording)
                        let segments: [Segment]
                        if let parakeet = engine as? ParakeetEngine {
                            progress.report(.transcription(recording.id), percent: 0, token: token)
                            segments = try await parakeet.run(url) { [progress] percent in
                                Task { @MainActor in
                                    progress.report(.transcription(recording.id), percent: percent, token: token)
                                }
                            }
                        } else {
                            segments = try await engine.run(url)
                        }
                        try Task.checkCancellation()
                        let candidate = result(segments, nil)
                        try candidate.validate(for: recording)
                        run = candidate
                    } catch {
                        if Task.isCancelled { return }
                        run = result([], error.localizedDescription)
                    }
                    try await Task.detached { try store.save(run) }.value
                    if engine is ParakeetEngine && run.failure == nil {
                        progress.report(.transcription(recording.id), percent: 100, token: token)
                    }
                    settings.set(queue.dropFirst(index + 1).map(\.name), forKey: key)
                    revision += 1
                } catch { issue = error.localizedDescription; return }
            }
        }
    }

    @discardableResult
    func waitForJob() async -> Bool {
        guard let job else { return false }
        await job.value
        return job.isCancelled
    }

    func refine(_ speakers: JointSpeakers, spans: [TimelineSpan], items: [Conversation],
                store: RecordingStore, force: Bool, rebuild: Bool = false,
                shouldYield: @escaping @Sendable () async -> Bool) {
        guard job == nil else { return }
        work = rebuild ? "Rebuilding groups" : "Checking speakers across recordings"
        issue = nil
        let token = progress.begin()
        job = Task {
            defer { progress.finish(token); work = nil; job = nil }
            do {
                _ = try await speakers.refine(spans, items: items, store: store, force: force, rebuild: rebuild,
                                              progress: { [progress] ids, percent in
                                                  Task { @MainActor in
                                                      progress.report(.review(ids), percent: percent, token: token)
                                                  }
                                              },
                                              shouldYield: shouldYield)
            } catch {
                if !Task.isCancelled { issue = "Speaker review unavailable. " + error.localizedDescription }
            }
        }
    }

    func analyze(_ group: SavedGroup, store: RecordingStore) {
        guard job == nil else { return }
        analysisFailure = nil
        issue = nil
        work = "Summarizing on this iPhone"
        let token = progress.begin(.summary(group.revision))
        job = Task {
            defer { progress.finish(token); work = nil; job = nil }
            do {
                let insights = try await LocalAnalysis.analyze(group.draft) { [progress] percent in
                    Task { @MainActor in
                        progress.report(.summary(group.revision), percent: percent, token: token)
                    }
                }
                try Task.checkCancellation()
                try await Task.detached { try GroupStore(store).save(insights, for: group) }.value
                if group.draft.kind == .conversation {
                    await notifySummary(insights.summary, groupID: group.id)
                }
            } catch {
                if !Task.isCancelled {
                    analysisFailure = error.localizedDescription
                    issue = "Analysis unavailable. " + error.localizedDescription
                }
            }
        }
    }

    private func notifySummary(_ summary: String, groupID: UUID) async {
        let id = "conversation.summary." + groupID.uuidString
        guard !UserDefaults.standard.bool(forKey: id) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Conversation summary"
        content.body = summary
        do {
            try await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
            UserDefaults.standard.set(true, forKey: id)
        } catch {
            // The saved summary remains available when alerts are disabled.
        }
    }

    nonisolated private static func footprint() -> UInt64? {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout.size(ofValue: info) / MemoryLayout<integer_t>.size)
        let capacity = Int(count)
        let status = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: capacity) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return status == KERN_SUCCESS ? info.phys_footprint : nil
    }
}

struct ModelsView: View {
    @ObservedObject var processing: Processing
    @ObservedObject var bench: Bench
    @AppStorage("autoSince") private var since = 0.0
    @AppStorage("backfillThrough") private var backfill = 0.0

    var body: some View {
        List {
            Section {
                Picker("Apple language", selection: $bench.locale) {
                    Text("English").tag("en-US")
                    Text("Svenska").tag("sv-SE")
                    Text("Latviešu").tag("lv-LV")
                }.disabled(bench.work != nil)
            } footer: {
                Text("Parakeet detects language automatically. Apple availability depends on this device and language.")
            }
            Section {
                Toggle("Transcribe new pendant clips", isOn: Binding(get: { since > 0 }, set: {
                    since = $0 ? Date().timeIntervalSince1970 : 0
                })).disabled(since == 0 && bench.statuses[ParakeetEngine().name] != "Installed")
                if backfill > 0 {
                    Button("Stop library transcription") { backfill = 0 }
                } else {
                    Button("Transcribe saved recordings") { backfill = Date().timeIntervalSince1970 }
                        .disabled(bench.statuses[ParakeetEngine().name] != "Installed")
                }
                Button("Rebuild conversations and monologues") {
                    Task { await processing.rebuildGroups() }
                }.disabled(bench.work != nil || processing.archive.spans.isEmpty || !JointSpeakers.installed)
            } footer: {
                Text("Rebuilding checks the original audio again and reuses saved transcripts. Changed groups get new summaries on this iPhone.")
            }
            Section("Local engines") {
                ForEach(bench.engines, id: \.name) { engine in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(engine.name).font(.headline)
                        Text(engine.version).font(.caption).foregroundStyle(.secondary)
                        Text(bench.statuses[engine.name] ?? "Checking…").font(.subheadline)
                        if bench.statuses[engine.name] != "Installed" {
                            Button("Download models", systemImage: "arrow.down.circle") { bench.install(engine) }
                                .disabled(bench.work != nil)
                        }
                    }.padding(.vertical, 6)
                }
            }
            JobStatus(bench: bench)
            Text("Downloads can use several GB. Keep the app open. Audio is processed on this iPhone.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .listStyle(.plain)
        .navigationTitle("Models")
        .task(id: bench.locale) { await bench.refresh() }
        .refreshable { await bench.refresh() }
    }
}

struct JobStatus: View {
    @ObservedObject var bench: Bench
    var body: some View {
        if let work = bench.work {
            HStack { ProgressView(); Text(work); Spacer(); Button("Cancel") { bench.cancel() } }
        }
        if let issue = bench.issue { Text(issue).foregroundStyle(.red) }
    }
}
