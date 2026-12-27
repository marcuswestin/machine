import BackgroundTasks
import SwiftUI

@MainActor
final class Processing {
    static let identifier = "local.omibench.process"
    let store: RecordingStore
    let pendant: PendantConnection
    let bench = Bench()
    private var attempted = Set<UUID>()
    private var working = false
    private var refreshPending = false
    private var foreground = false
    private var allowed = false

    init(_ store: RecordingStore) {
        self.store = store
        pendant = PendantConnection(store: store)
        #if DEBUG
        if CommandLine.arguments.contains("--qa-import"), pendant.bridge.remembered != nil,
           UserDefaults.standard.double(forKey: "autoSince") == 0 {
            UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "autoSince")
        }
        #endif
        BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.identifier, using: .main) { task in
            Task { @MainActor in self.background(task) }
        }
    }

    private var since: Double { UserDefaults.standard.double(forKey: "autoSince") }

    func schedule() {
        guard pendant.bridge.automatic || since > 0 else { return }
        do { try BGTaskScheduler.shared.submit(BGProcessingTaskRequest(identifier: Self.identifier)) }
        catch { bench.issue = "Background processing unavailable. Open the app to resume." }
    }

    func phaseChanged(_ phase: ScenePhase) {
        if phase == .active {
            foreground = true
            pendant.bridge.resumeIfNeeded()
            Task { await process() }
        } else if phase == .background {
            foreground = false
            if !allowed { bench.cancel(); attempted.removeAll() }
            schedule()
        }
    }

    private func background(_ task: BGTask) {
        guard !foreground, since > 0 || pendant.bridge.automatic else {
            task.setTaskCompleted(success: true)
            return
        }
        allowed = true
        schedule()
        let work = Task {
            defer { allowed = false; task.setTaskCompleted(success: !Task.isCancelled) }
            if pendant.bridge.automatic {
                pendant.bridge.resumeIfNeeded()
                for _ in 0..<20 where !Task.isCancelled && !foreground && pendant.bridge.automatic {
                    pendant.bridge.syncNow()
                    if pendant.bridge.draining { break }
                    try? await Task.sleep(for: .milliseconds(500))
                }
                while pendant.bridge.draining && !Task.isCancelled && !foreground {
                    try? await Task.sleep(for: .milliseconds(500))
                }
                try? await Task.sleep(for: .seconds(1))
            }
            guard !Task.isCancelled else { return }
            await process()
            if !Task.isCancelled { _ = try? await PublicationQueue.shared.sync(store) }
        }
        task.expirationHandler = {
            work.cancel()
            Task { @MainActor in
                if !self.foreground {
                    self.allowed = false
                    self.pendant.bridge.pauseSync()
                    self.bench.cancel()
                    self.attempted.removeAll()
                }
            }
        }
    }

    func process() async {
        guard foreground || allowed else { return }
        if working { refreshPending = true; return }
        guard bench.work == nil else { return }
        working = true
        defer {
            working = false
            if refreshPending {
                refreshPending = false
                Task { await process() }
            }
        }
        do {
            let clips = try await Task.detached { [store] in try Conversation.load(store) }.value
            for entry in clips where !entry.clip.source.hasPrefix("Synthetic · ") {
                guard foreground || allowed, !Task.isCancelled, bench.work == nil else { return }
                if entry.runs.isEmpty, since > 0, entry.clip.created.timeIntervalSince1970 >= since,
                   entry.clip.source == "Omi pendant", !attempted.contains(entry.id) {
                    await bench.refresh()
                    guard foreground || allowed, since > 0, !Task.isCancelled, bench.work == nil else { return }
                    attempted.insert(entry.id)
                    bench.start(entry.clip, store: store, remaining: [ParakeetEngine().name])
                    await bench.waitForJob()
                }
                guard entry.insights == nil, foreground || allowed, !Task.isCancelled, bench.work == nil else { continue }
                let latest = try await Task.detached { [store] in
                    try store.results(entry.clip).last { $0.failure == nil }
                }.value
                if let latest, !attempted.contains(latest.id), foreground || allowed, bench.work == nil {
                    attempted.insert(latest.id)
                    bench.analyze(latest, store: store)
                    await bench.waitForJob()
                }
            }
        } catch { bench.issue = error.localizedDescription }
        #if DEBUG
        if let entries = try? await Task.detached(operation: { [store] in try Conversation.load(store) }).value {
            let saved = entries.filter { $0.insights != nil }
            let categories = ["Enable Apple Intelligence", "still preparing", "does not support Apple Intelligence",
                              "language or locale", "context limit", "event references", "invalid", "unavailable."]
            let failure = categories.firstIndex { bench.issue?.contains($0) == true }
            let report = ["process": Int(ProcessInfo.processInfo.processIdentifier),
                          "clips": entries.count, "analyzed": saved.count,
                          "topics": saved.reduce(0) { $0 + ($1.insights?.topics.count ?? 0) },
                          "events": saved.reduce(0) { $0 + ($1.insights?.events.count ?? 0) },
                          "analysisIssue": bench.issue == nil ? 0 : (failure.map { $0 + 1 } ?? 99)]
            try? JSONEncoder().encode(report).write(to: URL.documentsDirectory.appendingPathComponent("analysis-check.txt"), options: .atomic)
        }
        #endif
    }
}
