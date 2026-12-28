import SwiftUI

struct Session: View {
    let store: RecordingStore
    let recording: Recording
    @ObservedObject var bench: Bench
    var focus: SourceRange? = nil
    @EnvironmentObject private var recorder: PhoneRecorder
    @EnvironmentObject private var processing: Processing
    @StateObject private var playback = RangePlayback()
    @State private var results: [Transcript] = []
    @State private var message: String?
    @State private var copying = false
    @State private var remaining = [String]()
    @State private var voices = 0
    @State private var issue: String?

    var body: some View {
        ScrollViewReader { proxy in
            List {
                Section("Saved locally") {
                    Text(recording.source).font(.headline)
                    let date = processing.archive.items.first { $0.id == recording.id }?.date ?? recording.created
                    Text(date.formatted() + String(format: "  ·  %.1f s", recording.duration))
                        .font(.subheadline)
                    let whole = SourceRange(recordingID: recording.id, runID: nil, start: 0, end: recording.duration)
                    playbackButton("recording", source: whole)
                    if let moment = unmatchedMoment {
                        playbackButton("moment", source: moment)
                    }
                    if let issue = playback.issue { Text(issue).foregroundStyle(.red) }
                    if results.isEmpty { PendingStages([.transcription], recordingID: recording.id) }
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
                if !results.isEmpty {
                    Review(results: results, audio: store.wav(recording), bench: bench, focus: focus,
                           playback: playback)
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
            }
            .task(id: results.first?.id) {
                guard let focus, let run = results.first(where: { $0.id == focus.runID }) else { return }
                let exact = run.segments.firstIndex { $0.start == focus.start && $0.end == focus.end }
                let overlap = run.segments.firstIndex { $0.end > focus.start && $0.start < focus.end }
                guard let index = exact ?? overlap else { return }
                await Task.yield()
                proxy.scrollTo("line.\(run.id).\(index)", anchor: .center)
            }
        }
        .listStyle(.plain)
        .libraryToolbar("Recording")
        .onChange(of: recorder.state) {
            if recorder.state != .idle { playback.stop() }
        }
        .navigationTitle("Recording")
        .navigationBarTitleDisplayMode(.inline)
        .task { await bench.refresh() }
        .task(id: bench.revision) { await reload() }
        .onDisappear { playback.stop() }
        .refreshable { await reload() }
    }

    private var unmatchedMoment: SourceRange? {
        guard let focus, focus.recordingID == recording.id, focus.start >= 0,
              focus.start < focus.end, focus.end <= recording.duration,
              let run = results.first(where: { $0.id == focus.runID }),
              !run.segments.contains(where: { $0.start < focus.end && focus.start < $0.end })
        else { return nil }
        return focus
    }

    private func playbackButton(_ title: String, source: SourceRange) -> some View {
        let playing = playback.active == [source]
        return Button((playing ? "Stop " : "Play ") + title, systemImage: playing ? "stop.circle" : "play.circle") {
            playback.toggle(source, store: store, items: processing.archive.items)
        }
        .disabled(recorder.state != .idle)
    }

    private func reload() async {
        remaining = UserDefaults.standard.stringArray(forKey: recording.id.uuidString) ?? []
        do {
            results = try await Task.detached { try store.results(recording).reversed().map { $0 } }.value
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
