import SwiftUI

struct Voices: View {
    @State private var profiles = [VoiceProfile]()
    @State private var removal: VoiceProfile?
    @State private var issue: String?

    var body: some View {
        List {
            if let issue { Text(issue).foregroundStyle(.orange) }
            Section {
                if profiles.isEmpty { Text("No remembered voices") }
                ForEach(profiles) { profile in
                    HStack {
                        Text(profile.name)
                        Spacer()
                        Button("Forget voice", role: .destructive) { removal = profile }
                    }
                }
            } footer: {
                Text("Open a transcript and select an animal name to review a sample. Profiles and confirmed labels stay on this iPhone. Forgetting removes both, leaving original recordings and transcripts intact.")
            }
        }
        .listStyle(.plain)
        .navigationTitle("Remembered voices")
        .task { await reload() }
        .confirmationDialog("Remove this voice and all its labels?", isPresented: Binding(
            get: { removal != nil }, set: { if !$0 { removal = nil } }), presenting: removal) { profile in
            Button("Forget \(profile.name)", role: .destructive) {
                Task {
                    do { try await VoiceVault.shared.forget(profile.id); await reload() }
                    catch { issue = error.localizedDescription }
                }
            }
        }
    }

    func reload() async {
        do { profiles = try await VoiceVault.shared.profiles() }
        catch { issue = error.localizedDescription }
    }
}

struct VoiceConsent: View {
    let run: Transcript
    let speaker: String
    let audio: URL
    @ObservedObject var bench: Bench
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject private var recorder: PhoneRecorder
    @State private var name = ""
    @State private var agreed = false
    @StateObject private var playback = RangePlayback()
    @State private var suggestion: VoiceProfile?
    @State private var issue: String?
    @State private var operation: Task<Void, Never>?
    var segments: [Segment] { run.segments.filter { $0.speaker == speaker } }

    var body: some View {
        Form {
            Section {
                Button(playback.playing ? "Stop sample" : "Play sample",
                       systemImage: playback.playing ? "stop.fill" : "play.fill") {
                    guard let part = segments.max(by: { $0.end - $0.start < $1.end - $1.start }) else { return }
                    playback.toggle(url: audio, from: part.start, duration: min(8, part.end - part.start))
                }
                .disabled(recorder.state != .idle || segments.isEmpty)
                if let issue = playback.issue { Text(issue).foregroundStyle(.orange) }
            } footer: { Text("Hand the phone to the speaker. Check the sample and the selected lines below before agreeing.") }
            Section {
                Toggle("This is my voice. I agree to compare it with remembered voices on this iPhone.", isOn: $agreed)
                    .disabled(operation != nil)
                if agreed {
                    Button("Check for a match") { extract(enroll: false) }
                    if let suggestion {
                        Button("Confirm this is \(suggestion.name)") {
                            operation = Task {
                                defer { operation = nil }
                                do {
                                    try await VoiceVault.shared.confirm(suggestion.id, run: run.id, speaker: speaker)
                                    if !Task.isCancelled { dismiss() }
                                } catch { if !Task.isCancelled { issue = error.localizedDescription } }
                            }
                        }
                    }
                    TextField("Name or nickname", text: $name)
                    Button("Remember my voice on this iPhone") { extract(enroll: true) }
                        .disabled(name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            } footer: {
                Text("Checking uses a temporary voice sample. Remember saves a voice profile for future comparisons. Matches can be wrong and require confirmation. Remove a profile in Remembered voices. Declining keeps the temporary label.")
            }.disabled(bench.work != nil || operation != nil)
            if let issue { Text(issue).foregroundStyle(.orange) }
            if let work = bench.work { ProgressView(work) }
            Section("Speech assigned to this voice") {
                ForEach(segments.indices, id: \.self) { i in Text(segments[i].text) }
            }
        }
        .listStyle(.plain)
        .navigationTitle(run.aliases[speaker] ?? "Voice")
        .libraryToolbar(run.aliases[speaker] ?? "Voice")
        .onChange(of: recorder.state) { if recorder.state != .idle { playback.stop() } }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
            playback.stop()
            operation?.cancel()
            agreed = false
            suggestion = nil
        }
        .onDisappear { playback.stop(); operation?.cancel() }
    }

    func extract(enroll: Bool) {
        guard agreed, operation == nil, bench.work == nil else { return }
        playback.stop()
        issue = nil
        suggestion = nil
        let requestedName = name
        bench.work = "Checking voice sample"
        operation = Task {
            defer { bench.work = nil; operation = nil; bench.revision += 1 }
            do {
                let vector = try await VoiceEmbedding.extract(audio: audio, segments: segments)
                try Task.checkCancellation()
                if enroll {
                    try await VoiceVault.shared.enroll(name: requestedName, embedding: vector, run: run.id, speaker: speaker)
                    if !Task.isCancelled { dismiss() }
                } else {
                    let match = try await VoiceVault.shared.suggestion(vector)
                    try Task.checkCancellation()
                    guard agreed else { return }
                    suggestion = match
                    if suggestion == nil { issue = "No confident match. The temporary label stays." }
                }
            } catch { if !Task.isCancelled { issue = error.localizedDescription } }
        }
    }
}
