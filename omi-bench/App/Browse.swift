import SwiftUI
import AVFoundation

struct Browse: View {
    let items: [Conversation]
    let store: RecordingStore
    @ObservedObject var bench: Bench
    @Binding var topic: String?
    @Binding var query: String
    let history: Bool
    @State private var player: AVAudioPlayer?
    @State private var issue: String?

    var filtered: [Conversation] {
        guard let topic else { return items }
        return items.filter { $0.insights?.topics.contains(topic) == true }
    }

    var body: some View {
        NavigationStack {
            List {
                if let issue { Text(issue).foregroundStyle(.orange) }
                if history {
                    let groups = Conversation.history(items)
                    ForEach(groups.indices, id: \.self) { i in
                        let group = groups[i]
                        let day = Calendar.current.startOfDay(for: group[0].date)
                        if i == 0 || !Calendar.current.isDate(groups[i-1][0].date, inSameDayAs: day) {
                            Text(day.formatted(date: .complete, time: .omitted)).font(.headline).listRowBackground(Color.clear)
                        }
                        Section {
                            ForEach(group) { entry in
                                row(entry.source, entry.title, entry.offset, nil)
                            }
                        }
                    }
                    if groups.isEmpty { Text("Moments will appear here as recordings arrive.") }
                } else {
                    if let topic {
                        Button("Clear topic · \(topic)", systemImage: "xmark.circle") { self.topic = nil }
                    } else if query.isEmpty {
                        let topics = Set(items.flatMap { $0.insights?.topics ?? [] }).sorted()
                        Section("Topics") {
                            if topics.isEmpty { Text("Topics appear after on-device analysis.").foregroundStyle(.secondary) }
                            ForEach(topics, id: \.self) { tag in
                                Button(tag, systemImage: "number") { topic = tag }
                            }
                        }
                    }
                    if query.isEmpty {
                        ForEach(filtered) { item in row(item, item.preview, 0, nil) }
                    } else {
                        let hits = filtered.flatMap { $0.matches(query) }
                        if hits.isEmpty { ContentUnavailableView.search(text: query) }
                        ForEach(hits) { hit in
                            let name = hit.part.speaker.flatMap { hit.run.aliases[$0] } ?? "Unknown"
                            row(hit.conversation, hit.part.text, hit.part.start, name + " · " + hit.run.engine)
                        }
                    }
                }
            }
            .navigationTitle(history ? "History" : "Search")
            .toolbar {
                if player != nil {
                    Button("Stop", systemImage: "stop.fill") { player?.stop(); player = nil }
                }
            }
            .onDisappear { player?.stop(); player = nil }
        }
    }

    func row(_ item: Conversation, _ title: String, _ offset: Double, _ subtitle: String?) -> some View {
        HStack {
            Button {
                do {
                    player?.stop()
                    player = try ClipPlayback.play(store.wav(item.clip), from: offset)
                    issue = nil
                } catch { issue = error.localizedDescription }
            } label: { Image(systemName: "play.circle.fill").font(.title2) }
                .buttonStyle(.borderless).accessibilityLabel("Play from here")
            NavigationLink {
                Session(store: store, recording: item.clip, bench: bench)
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    Text(item.date.addingTimeInterval(offset).formatted(date: history ? .omitted : .abbreviated, time: .shortened))
                        .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    Text(title)
                    if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
                }
            }
        }
    }
}
