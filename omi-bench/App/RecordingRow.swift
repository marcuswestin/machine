import SwiftUI

struct RecordingRow: View {
    let item: Conversation
    let store: RecordingStore
    let bench: Bench
    let sync: SyncStatus?
    let select: (String) -> Void
    @State private var names = [String: String]()

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            NavigationLink {
                Session(store: store, recording: item.clip, bench: bench)
            } label: {
                VStack(alignment: .leading, spacing: 7) {
                    HStack {
                        Text(item.date.formatted(date: .abbreviated, time: .shortened))
                        Text("·")
                        Text(Duration.seconds(item.clip.duration).formatted(.time(pattern: .minuteSecond)))
                        if let sync {
                            Image(systemName: sync == .uploaded ? "checkmark.icloud" : "icloud.and.arrow.up")
                                .accessibilityLabel(sync == .uploaded ? "Uploaded" : "Upload unconfirmed")
                        }
                    }.font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Text(item.preview).font(.body.weight(.medium)).lineLimit(3)
                    if let run = item.run, run.speakerCount > 0 {
                        let labels = run.aliases.merging(names) { _, name in name }
                        Label(labels.values.sorted().joined(separator: ", "), systemImage: "person.2")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    if item.clip.source.hasPrefix("Synthetic · ") {
                        Text(item.clip.source).font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if let tags = item.insights?.topics, !tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack {
                        ForEach(Array(Set(tags)).sorted(), id: \.self) { topic in
                            Button(topic) { select(topic) }.buttonStyle(.bordered).buttonBorderShape(.capsule).controlSize(.small)
                        }
                    }
                }
            }
        }
        .padding(.vertical, 5)
        .task(id: item.run?.id) {
            names = [:]
            if let run = item.run { names = (try? await VoiceVault.shared.names(run: run.id)) ?? [:] }
        }
    }
}
