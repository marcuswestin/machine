import Foundation

extension Transcript {
    // First appearance is stable within one run. Never imply a biometric match.
    var aliases: [String: String] {
        let names = ["Fox", "Otter", "Panda", "Wren", "Bear", "Lynx", "Koala", "Finch", "Hare", "Owl", "Puffin", "Seal"]
        var result = [String: String]()
        for segment in segments {
            guard let speaker = segment.speaker, result[speaker] == nil else { continue }
            let i = result.count
            result[speaker] = names[i % names.count] + (i >= names.count ? " \(i / names.count + 1)" : "")
        }
        return result
    }
}

struct Conversation: Identifiable, Sendable {
    let clip: Recording
    let date: Date
    let runs: [Transcript]
    let insights: Insights?
    var id: UUID { clip.id }
    var run: Transcript? { runs.first { $0.failure == nil } }
    var preview: String {
        insights?.summary ?? run?.segments.first.map { "“" + String($0.text.prefix(180)) + "”" }
            ?? (runs.isEmpty ? "Awaiting transcription" : "Transcription failed · tap to review")
    }

    static func load(_ store: RecordingStore) throws -> [Self] {
        try store.recordings().map { clip in
            let runs = Array(try store.results(clip).reversed())
            let analysis = try runs.first(where: { $0.failure == nil }).flatMap { try store.insights(for: $0) }
            let first = store.directory(clip.id).appendingPathComponent("raw/00000000000000000000")
            var date = clip.created
            if clip.source == "Omi pendant",
               let data = try? Data(contentsOf: first.appendingPathComponent("index.json")),
               let receipt = try? JSONDecoder().decode(Receipt.self, from: data) {
                if let seconds = receipt.timestamps.first, seconds >= 1_700_000_000, seconds < 0x80000000 {
                    date = Date(timeIntervalSince1970: Double(seconds))
                } else if receipt.start == nil, let bytes = try? Data(contentsOf: first.appendingPathComponent("packets.bin")),
                          let log = try? JSONDecoder().decode(LiveLog.self, from: bytes) {
                    date = log.packets.first?.received ?? date
                }
            }
            return Self(clip: clip, date: date, runs: runs, insights: analysis)
        }.sorted { $0.date > $1.date }
    }

    struct Hit: Identifiable {
        let conversation: Conversation
        let run: Transcript
        let index: Int
        var part: Segment { run.segments[index] }
        var id: String { "\(run.id)-\(index)" }
    }

    func matches(_ text: String) -> [Hit] {
        let query = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return runs.flatMap { run in
            run.segments.indices.compactMap { i -> Hit? in
                guard run.segments[i].text.localizedStandardContains(query) else { return nil }
                return Hit(conversation: self, run: run, index: i)
            }
        }
    }

    struct Entry: Identifiable {
        let source: Conversation
        let title: String
        let offset: Double
        var date: Date { source.date.addingTimeInterval(offset) }
        var id: String { "\(source.id)-\(offset)-\(title)" }
    }

    static func history(_ items: [Self]) -> [[Entry]] {
        let entries = items.flatMap { item -> [Entry] in
            if let events = item.insights?.events, !events.isEmpty {
                return events.map { Entry(source: item, title: $0.title, offset: $0.start) }
            }
            return [Entry(source: item, title: item.preview, offset: 0)]
        }.sorted { $0.date < $1.date }
        var groups = [[Entry]]()
        for entry in entries {
            if let last = groups.last?.last, last.source.id != entry.source.id,
               Calendar.current.isDate(entry.date, inSameDayAs: last.date),
               abs(entry.date.timeIntervalSince(last.source.date) - last.source.clip.duration) < 120,
               !Set(last.source.insights?.topics.map { $0.lowercased() } ?? [])
                .isDisjoint(with: entry.source.insights?.topics.map { $0.lowercased() } ?? []) {
                groups[groups.count - 1].append(entry)
            } else { groups.append([entry]) }
        }
        return groups.reversed()
    }
}
