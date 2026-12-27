import SwiftUI
import AVFoundation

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
    @State private var name = ""
    @State private var agreed = false
    @State private var player: AVAudioPlayer?
    @State private var preview: Task<Void, Never>?
    @State private var suggestion: VoiceProfile?
    @State private var issue: String?
    @State private var operation: Task<Void, Never>?
    var segments: [Segment] { run.segments.filter { $0.speaker == speaker } }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Button("Play sample", systemImage: "play.circle") {
                        guard let part = segments.max(by: { $0.end - $0.start < $1.end - $1.start }) else { return }
                        stop()
                        do {
                            player = try ClipPlayback.play(audio, from: part.start)
                            preview = Task {
                                do { try await Task.sleep(for: .seconds(min(8, part.end - part.start))); player?.stop() }
                                catch {}
                            }
                        } catch { issue = error.localizedDescription }
                    }
                    Button("Stop sample") { stop() }
                } footer: { Text("Hand the phone to the speaker. Check the sample and the selected lines below before agreeing.") }
                Section {
                    Toggle("This is my voice. I agree to compare it with remembered voices on this iPhone.", isOn: $agreed)
                        .disabled(operation != nil)
                    if agreed {
                        Button("Check for a match") { extract(enroll: false) }
                        if let suggestion {
                            Button("Confirm this is \(suggestion.name)") {
                                Task {
                                    do {
                                        try await VoiceVault.shared.confirm(suggestion.id, run: run.id, speaker: speaker)
                                        dismiss()
                                    } catch { issue = error.localizedDescription }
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
            .navigationTitle(run.aliases[speaker] ?? "Voice")
            .toolbar { Button("Decline") { operation?.cancel(); dismiss() } }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.didEnterBackgroundNotification)) { _ in
                stop()
                operation?.cancel()
                agreed = false
                suggestion = nil
            }
            .onDisappear { stop(); operation?.cancel() }
        }
    }

    func stop() { preview?.cancel(); player?.stop() }

    func extract(enroll: Bool) {
        guard agreed, operation == nil, bench.work == nil else { return }
        stop()
        issue = nil
        suggestion = nil
        bench.work = "Checking voice sample"
        operation = Task {
            defer { bench.work = nil; operation = nil; bench.revision += 1 }
            do {
                let vector = try await VoiceEmbedding.extract(audio: audio, segments: segments)
                try Task.checkCancellation()
                if enroll {
                    try await VoiceVault.shared.enroll(name: name, embedding: vector, run: run.id, speaker: speaker)
                    dismiss()
                } else {
                    suggestion = try await VoiceVault.shared.suggestion(vector)
                    if suggestion == nil { issue = "No confident match. The temporary label stays." }
                }
            } catch { if !Task.isCancelled { issue = error.localizedDescription } }
        }
    }
}
