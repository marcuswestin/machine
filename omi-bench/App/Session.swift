import SwiftUI

struct Session: View {
    let store: RecordingStore
    let recording: Recording
    @ObservedObject var bench: Bench
    @State private var analysis: Insights?
    @State private var results: [Transcript] = []
    @State private var message: String?
    @State private var copying = false
    @State private var remaining = [String]()
    @State private var voices = 0
    @State private var issue: String?

    var body: some View {
        List {
            Section("Saved locally") {
                Text(recording.source).font(.headline)
                Text(recording.created.formatted() + String(format: "  ·  %.1f s", recording.duration))
                    .font(.subheadline)
                if store.selectedFolderName != nil {
                    Button("Publish audio and results", systemImage: "icloud.and.arrow.up") {
                        publish()
                    }.disabled(copying || bench.work != nil)
                    if let message { Text(message).font(.footnote) }
                } else {
                    Text("Choose a folder in Recordings to publish copies.").font(.footnote)
                }
                if let issue { Text(issue).foregroundStyle(.red) }
            }
            Section {
                ForEach(bench.engines, id: \.name) { engine in
                    let ready = bench.statuses[engine.name] == "Installed"
                    Toggle(isOn: Binding(get: { bench.selected.contains(engine.name) }, set: { enabled in
                        if enabled { bench.selected.insert(engine.name) } else { bench.selected.remove(engine.name) }
                    })) {
                        VStack(alignment: .leading) {
                            Text(engine.name)
                            Text(ready ? engine.version : "Check availability in Models").font(.caption).foregroundStyle(.secondary)
                        }
                    }.disabled(!ready || bench.work != nil)
                }
                Picker("Known speaker count", selection: $voices) {
                    Text("Automatic").tag(0)
                    ForEach(1...6, id: \.self) { Text(String($0)).tag($0) }
                }.disabled(bench.work != nil)
                if !remaining.isEmpty && bench.work == nil {
                    Button("Resume unfinished engines") {
                        let key = recording.id.uuidString + ".locale"
                        bench.locale = UserDefaults.standard.string(forKey: key) ?? bench.locale
                        voices = UserDefaults.standard.integer(forKey: recording.id.uuidString + ".voices")
                        Task {
                            await bench.refresh()
                            bench.start(recording, store: store, remaining: remaining, voices: voices)
                        }
                    }.disabled(copying)
                }
                Button(results.isEmpty ? "Run selected" : "Run again", systemImage: "play.fill") {
                    bench.start(recording, store: store, voices: voices)
                }.disabled(bench.selected.isEmpty || bench.work != nil || copying)
                JobStatus(bench: bench)
            } header: { Text("Transcribe") } footer: {
                Text("Runs use the same WAV, one at a time. Switching to the background requests cancellation. Resume restarts the unfinished model.")
            }
            if let run = results.first(where: { $0.failure == nil }) {
                Section("On-device summary") {
                    if let analysis {
                        Text(analysis.summary)
                        Text(analysis.topics.joined(separator: " · ")).foregroundStyle(.secondary)
                    } else {
                        Button("Analyze transcript") { bench.analyze(run, store: store) }.disabled(bench.work != nil)
                    }
                }
            }
            if !results.isEmpty { Review(results: results, audio: store.wav(recording), bench: bench) }
        }
        .navigationTitle("Session")
        .navigationBarTitleDisplayMode(.inline)
        .task { await bench.refresh() }
        .task(id: bench.revision) { await reload() }
        .refreshable { await reload() }
    }

    private func reload() async {
        remaining = UserDefaults.standard.stringArray(forKey: recording.id.uuidString) ?? []
        do {
            results = try await Task.detached { try store.results(recording).reversed().map { $0 } }.value
            analysis = try results.first(where: { $0.failure == nil }).flatMap { try store.insights(for: $0) }
            if store.selectedFolderName != nil {
                let status = try await Task.detached { try store.status(recording) }.value
                message = status == .uploaded ? "iCloud reports uploaded" : "Upload unconfirmed · pull to refresh"
            }
        } catch { issue = error.localizedDescription }
    }

    private func publish() {
        copying = true
        issue = nil
        message = "Copying…"
        Task {
            defer { copying = false }
            do {
                let status = try await Task.detached { try store.publish(recording) }.value
                message = status == .uploaded ? "iCloud reports uploaded" : "Copied · upload \(status.rawValue)"
            } catch {
                message = "Publication incomplete · originals retained"
                issue = error.localizedDescription
            }
        }
    }
}
