import AVFoundation
import SwiftUI

struct Review: View {
    let results: [Transcript]
    let audio: URL
    @ObservedObject var bench: Bench
    @State private var speaker: String?
    @State private var names = [String: String]()
    @State private var choice: UUID?
    @State private var player: AVAudioPlayer?
    @State private var playbackError: String?

    var body: some View {
        Section("Compare runs") {
            ForEach(results) { run in
                Button { choice = run.id } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(run.engine).bold()
                            Spacer()
                            if (choice ?? results.first?.id) == run.id {
                                Image(systemName: "checkmark.circle.fill")
                            }
                        }
                        Text(run.version + " · " + run.created.formatted()).font(.caption)
                        if let failure = run.failure {
                            Text(failure).foregroundStyle(.red)
                        } else {
                            Text(String(format: "%.1f s  ·  %.2f× real time  ·  %d speakers  ·  %d turns",
                                        run.elapsed, run.speed, run.speakerCount, run.turnCount))
                            Text(String(format: "Last segment %.1f of %.1f s", run.lastEnd, run.duration))
                            if run.needsCoverageReview {
                                Text("Check the ending for missed speech or silence.").foregroundStyle(.orange)
                            }
                        }
                        Text("Thermal \(run.thermal ?? "unknown")" +
                            (run.memoryBytes.map { " · \($0 / 1_048_576) MiB at finish" } ?? ""))
                            .font(.caption).foregroundStyle(.secondary)
                    }.font(.subheadline).foregroundStyle(.primary)
                }
            }
        }
        if let run = results.first(where: { $0.id == choice }) ?? results.first {
            let aliases = run.aliases.merging(names) { _, name in name }
            Section {
                ForEach(aliases.keys.sorted(), id: \.self) { key in
                    Button(aliases[key] ?? key, systemImage: "person.wave.2") {
                        player?.stop()
                        speaker = key
                    }
                }
                Text("Animal names apply only to this run.").font(.caption).foregroundStyle(.secondary)
                Button("Stop playback", systemImage: "stop.circle") { player?.stop() }
                if let playbackError { Text(playbackError).foregroundStyle(.red) }
                ForEach(run.segments.indices, id: \.self) { index in
                    let part = run.segments[index]
                    VStack(alignment: .leading, spacing: 8) {
                        Button {
                            do {
                                player?.stop()
                                player = try ClipPlayback.play(audio, from: part.start)
                                playbackError = nil
                            } catch { playbackError = error.localizedDescription }
                        } label: {
                            Label(String(format: "%.2f–%.2fs  ·  %@", part.start, part.end, part.speaker.flatMap { aliases[$0] } ?? "Unknown") +
                                  (part.confidence.map { String(format: "  ·  %.0f%%", $0 * 100) } ?? ""),
                                  systemImage: "play.circle")
                        }.buttonStyle(.borderless).font(.subheadline)
                        if let event = part.event { Text(event).italic() }
                        Text(part.text).textSelection(.enabled)
                    }
                }
            } header: { Text(run.engine) }
            .task(id: run.id) { names = (try? await VoiceVault.shared.names(run: run.id)) ?? [:] }
            .sheet(isPresented: Binding(get: { speaker != nil }, set: { if !$0 { speaker = nil } }), onDismiss: {
                Task { names = (try? await VoiceVault.shared.names(run: run.id)) ?? [:] }
            }) {
                if let speaker {
                    VoiceConsent(run: run, speaker: speaker, audio: audio, bench: bench)
                        .pendantMic()
                }
            }
            .onDisappear { player?.stop() }
        }
    }
}
