import SwiftUI

struct MacRecordings: View {
    @ObservedObject var worker: MacWorker
    let search: String
    @State private var matches: [RemoteLibrary.Clip] = []
    @State private var selection: UUID?

    var body: some View {
        HStack(spacing: 16) {
            List(selection: $selection) {
                ForEach(matches) { item in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(item.date, format: .dateTime.month().day().hour().minute())
                            Spacer()
                            Text(item.clip.duration.formatted(.number.precision(.fractionLength(0))) + "s")
                        }.font(.caption).foregroundStyle(MacTheme.muted)
                        Text(item.run?.segments.first?.text ?? item.runs.first?.failure ?? "Awaiting transcription")
                            .lineLimit(2)
                    }
                    .padding(.vertical, 6).tag(item.id)
                }
            }
            .frame(minWidth: 260, idealWidth: 320, maxWidth: 380).macPanel()
            if let item = matches.first(where: { $0.id == selection }) ?? matches.first {
                detail(item)
            } else {
                ContentUnavailableView(worker.lastChecked == nil ? "Checking iCloud…" : "No matching recordings",
                                       systemImage: "waveform")
            }
        }
        .task(id: SearchKey(scan: worker.lastChecked, text: search)) { await filter() }
        .onChange(of: selection) { worker.stopPlayback() }
    }

    private struct SearchKey: Equatable {
        let scan: Date?
        let text: String
    }

    private func filter() async {
        let clips = worker.library.recordings
        let text = search
        if text.isEmpty { matches = clips; return }
        try? await Task.sleep(for: .milliseconds(160))
        guard !Task.isCancelled else { return }
        let results = await Task.detached {
            let query = TranscriptQuery(text)
            return clips.filter { $0.run.map { !query.matches(in: $0.segments.map(\.text)).isEmpty } ?? false }
        }.value
        if !Task.isCancelled { matches = results }
    }

    private func detail(_ item: RemoteLibrary.Clip) -> some View {
        let range = SourceRange(recordingID: item.id, runID: item.run?.id, start: 0, end: item.clip.duration)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                HStack {
                    Text(item.date, format: .dateTime.month(.wide).day().year().hour().minute().second())
                        .font(.title3.bold())
                    Spacer()
                    let playing = worker.playing == [range]
                    Button(playing ? "Stop" : "Play", systemImage: playing ? "stop.fill" : "play.fill") {
                        worker.togglePlayback([range])
                    }
                    Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([item.folder]) }
                }
                Text(item.clip.source).foregroundStyle(MacTheme.muted)
                if let run = item.run {
                    let thread = MessageThread(run: run)
                    ForEach(Array(thread.messages.enumerated()), id: \.offset) { _, message in
                        Button { worker.togglePlayback([message.source]) } label: {
                            VStack(alignment: .leading, spacing: 6) {
                                Text(message.name).font(.caption).foregroundStyle(MacTheme.teal)
                                Text(message.text).multilineTextAlignment(.leading)
                            }
                        }.buttonStyle(.plain)
                    }
                } else {
                    Text(item.runs.first?.failure ?? "Awaiting transcription")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(22)
        }.macPanel()
    }
}

struct MacVoices: View {
    @ObservedObject var worker: MacWorker
    @Binding var selected: UUID?
    @Binding var page: MacWorkspace.Page

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Text("Speaker labels apply within each conversation.").foregroundStyle(MacTheme.muted)
            List(worker.library.groups) { group in
                let thread = MessageThread(lines: group.draft.segments, multipleParticipants: group.draft.kind == .conversation)
                let speakers = Set(thread.messages.compactMap { $0.participant == nil ? nil : $0.name })
                Button {
                    selected = group.id
                    page = .conversations
                } label: {
                    HStack {
                        Image(systemName: "person.wave.2").foregroundStyle(MacTheme.teal)
                        VStack(alignment: .leading, spacing: 6) {
                            Text(speakers.isEmpty ? "Unknown speakers" : speakers.sorted().joined(separator: " · "))
                                .font(.headline)
                            Text(group.insights?.summary ?? thread.messages.first?.text ?? "No transcript")
                                .lineLimit(2).foregroundStyle(MacTheme.muted)
                        }
                        Spacer()
                        Image(systemName: "chevron.right")
                    }.padding(.vertical, 8).contentShape(Rectangle())
                }.buttonStyle(.plain)
            }
            .macPanel()
            .overlay {
                if worker.library.groups.isEmpty { ContentUnavailableView("No conversations yet", systemImage: "person.wave.2") }
            }
        }
    }
}

struct MacNotes: View {
    @ObservedObject var worker: MacWorker
    @Binding var selected: UUID?
    @Binding var page: MacWorkspace.Page

    var body: some View {
        List(worker.notes) { note in
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(note.date, format: .dateTime.month().day().hour().minute())
                    Spacer()
                    if let id = note.groupID, worker.library.groups.contains(where: { $0.id == id }) {
                        Button("Open conversation") { selected = id; page = .conversations }
                    }
                }.foregroundStyle(MacTheme.muted)
                Text(note.text).textSelection(.enabled)
            }.padding(12)
        }
        .macPanel()
        .overlay {
            if worker.notes.isEmpty { ContentUnavailableView("No notes on this Mac", systemImage: "note.text") }
        }
    }
}
