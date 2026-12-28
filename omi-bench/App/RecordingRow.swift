import SwiftUI

struct RecordingRow: View {
    let item: Conversation
    let sync: SyncStatus?
    var groups: [SavedGroup] = []
    var index: BrowseIndex?
    var showDate = true
    var play: ((SourceRange) -> Void)?
    @State private var names = [String: String]()

    var body: some View {
        let preview = messagePreview
        let line = preview == nil ? index?.recordingPreview(for: item) : nil
        let time = preview?.items.first?.timestamp ?? line?.timestamp
        let stamp = (time?.date ?? item.date).formatted(date: showDate ? .abbreviated : .omitted, time: .shortened)
        return VStack(alignment: .leading, spacing: 9) {
            NavigationLink(value: LibraryRoute.recording(id: item.id, focus: nil)) {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(stamp)
                        Text("·")
                        Text(Duration.seconds(item.clip.duration).formatted(.time(pattern: .minuteSecond)))
                        if let sync {
                            Image(systemName: sync == .uploaded ? "checkmark.icloud" : "icloud.and.arrow.up")
                                .accessibilityLabel(sync == .uploaded ? "Uploaded" : "Upload unconfirmed")
                        }
                    }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    if item.runs.isEmpty {
                        PendingStages([.transcription], recordingID: item.id)
                    } else if preview == nil {
                        Text(line?.text ?? item.preview).font(.subheadline).lineLimit(3)
                    }
                    if item.isPhoneMonologue || item.isComment || item.clip.source.hasPrefix("Synthetic · ") {
                        Text(item.clip.source).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if let preview, let play {
                MessagePreview(preview: preview, play: play)
            }
        }
        .accessibilityIdentifier("recording.\(item.id)")
        .padding(.vertical, 5)
        .task(id: item.run?.id) {
            names = [:]
            if let run = item.run { names = (try? await VoiceVault.shared.names(run: run.id)) ?? [:] }
        }
    }

    private var messagePreview: BrowseIndex.Preview? {
        guard let run = item.run, let index, play != nil else { return nil }
        let multi = groups.includesConversation(run)
        guard run.speakerCount > 1 || multi || run.segments.contains(where: { $0.speaker == nil }) else {
            return nil
        }
        return index.preview(MessageThread(run: run, names: names, multipleParticipants: multi))
    }
}
