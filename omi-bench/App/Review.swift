import SwiftUI

struct Review: View {
    let results: [Transcript]
    let audio: URL
    @ObservedObject var bench: Bench
    var focus: SourceRange? = nil
    @ObservedObject var playback: RangePlayback
    @EnvironmentObject private var recorder: PhoneRecorder
    @EnvironmentObject private var processing: Processing
    @State private var speaker: String?
    @State private var names = [String: String]()
    @State private var choice: UUID?

    var body: some View {
        Section {
            DisclosureGroup("Compare runs") {
                ForEach(results) { run in
                    Button { playback.stop(); choice = run.id } label: {
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(run.engine).bold()
                                Spacer()
                                if (choice ?? focus?.runID ?? results.first?.id) == run.id {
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
        }
        if let run = results.first(where: { $0.id == (choice ?? focus?.runID) }) ?? results.first {
            let aliases = run.aliases.merging(names) { _, name in name }
            let thread = MessageThread(run: run, names: names,
                                       multipleParticipants: processing.archive.groups.includesConversation(run))
            Section {
                if !aliases.isEmpty {
                    DisclosureGroup("Speakers") {
                        ForEach(aliases.keys.sorted(), id: \.self) { key in
                            Button(aliases[key] ?? key, systemImage: "person.wave.2") {
                                playback.stop()
                                speaker = key
                            }
                        }
                        Text("Animal names apply only to this run.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                let archive = processing.archive
                let timeline = BrowseIndex(items: archive.items, groups: archive.groups, spans: archive.spans)
                ForEach(run.segments.indices, id: \.self) { index in
                    let part = run.segments[index]
                    let message = thread.messages[index]
                    VStack(alignment: .leading, spacing: 8) {
                        if let event = part.event { Text(event).italic() }
                        if !message.text.isEmpty {
                            Button {
                                playback.toggle(message.source, store: processing.store, items: archive.items)
                            } label: {
                                MessageBubble(text: message.text, participant: message.participant, name: message.name,
                                              source: message.source, timestamp: timeline.timestamp(for: message.source))
                            }
                            .buttonStyle(.plain)
                            .opacity(playback.active == [message.source] ? 0.65 : 1)
                            .disabled(recorder.state != .idle)
                            .accessibilityHint(playback.active == [message.source] ? "Stop playback" : "Play this message")
                        }
                    }
                    .id("line.\(run.id).\(index)")
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("line.\(run.id).\(index)")
                }
            } header: { Text(run.engine) }
            .task(id: run.id) { names = (try? await VoiceVault.shared.names(run: run.id)) ?? [:] }
            .navigationDestination(item: $speaker) { speaker in
                VoiceConsent(run: run, speaker: speaker, audio: audio, bench: bench)
            }
            .onChange(of: speaker) {
                if speaker == nil { Task { names = (try? await VoiceVault.shared.names(run: run.id)) ?? [:] } }
            }
        }
    }
}
