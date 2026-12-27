import Foundation
import SwiftUI

protocol LocalEngine: Sendable {
    var name: String { get }
    var version: String { get }
    func status() async -> String
    func install() async throws
    func run(_ url: URL) async throws -> [Segment]
}

@MainActor
final class Bench: ObservableObject {
    @Published var locale = "en-US"
    @Published var selected = Set<String>()
    @Published var statuses = [String: String]()
    @Published var work: String?
    @Published var issue: String?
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
        }
    }

    func cancel() {
        guard let job else { return }
        job.cancel()
        work = "Stopping after the current operation…"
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
        job = Task {
            defer { work = nil; job = nil; revision += 1 }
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
                        let segments = try await engine.run(store.wav(recording))
                        try Task.checkCancellation()
                        let candidate = result(segments, nil)
                        try candidate.validate(for: recording)
                        run = candidate
                    } catch {
                        if Task.isCancelled { return }
                        run = result([], error.localizedDescription)
                    }
                    try await Task.detached { try store.save(run) }.value
                    settings.set(queue.dropFirst(index + 1).map(\.name), forKey: key)
                    revision += 1
                } catch { issue = error.localizedDescription; return }
            }
        }
    }

    func waitForJob() async { await job?.value }

    func analyze(_ run: Transcript, store: RecordingStore) {
        guard job == nil else { return }
        issue = nil
        work = "Summarizing on this iPhone"
        job = Task {
            defer { work = nil; job = nil; revision += 1 }
            do {
                let insights = try await LocalAnalysis.analyze(run)
                try Task.checkCancellation()
                try await Task.detached { try store.saveInsights(insights, for: run) }.value
            } catch {
                if !Task.isCancelled { issue = "Analysis unavailable. " + error.localizedDescription }
            }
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
    @ObservedObject var bench: Bench
    @AppStorage("autoSince") private var since = 0.0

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
            } footer: {
                Text("Uses installed Parakeet and speaker detection for clips saved after enabling. Summaries run locally when available.")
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
