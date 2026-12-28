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
    var analysisRunID: UUID? = nil
    var comment: CommentLink? = nil
    var id: UUID { clip.id }
    var run: Transcript? { runs.first { $0.failure == nil } }
    var hasNoRecognizedWords: Bool { run == nil && runs.first?.failure == "No speech was recognized." }
    var isPhoneMonologue: Bool { clip.source == "Monologue" }

    // A press is an explicit boundary, even before speech recognition finishes.
    var phoneMonologue: GroupDraft? {
        guard isPhoneMonologue else { return nil }
        let range = SourceRange(recordingID: id, runID: run?.id, start: 0, end: clip.duration)
        let lines = run?.segments.map { part in
            GroupLine(source: SourceRange(recordingID: id, runID: run?.id, start: part.start, end: part.end),
                      text: part.text, speaker: part.speaker.flatMap { run?.aliases[$0] })
        } ?? []
        return GroupDraft(kind: .monologue, ranges: [range], evidence: "iPhone microphone", segments: lines)
    }
    var preview: String {
        if let run {
            let text = run.segments.lazy.map(\.text).filter { !$0.isEmpty }.joined(separator: " ")
            if !text.isEmpty { return String(text.prefix(240)) }
        }
        if runs.isEmpty { return "Awaiting transcription" }
        if runs.first?.failure != nil {
            return hasNoRecognizedWords ? "No words recognized" : "Transcription failed · tap to review"
        }
        return "No words recognized"
    }

    static func load(_ store: RecordingStore) throws -> [Self] {
        try store.recordings().map { try read($0, store: store) }.sorted { $0.date > $1.date }
    }

    static func read(_ clip: Recording, store: RecordingStore) throws -> Self {
        let runs = Array(try store.results(clip).reversed())
        // A later transcription must not hide previously saved history.
        var analysis: Insights?
        var analysisRunID: UUID?
        for run in runs where run.failure == nil {
            if let saved = try store.insights(for: run) {
                analysis = saved
                analysisRunID = run.id
                break
            }
        }
        let first = store.directory(clip.id).appendingPathComponent("raw/00000000000000000000")
        var date = clip.created
        if clip.source == "Omi pendant",
           let data = try? Data(contentsOf: first.appendingPathComponent("index.json")),
           let receipt = try? JSONDecoder().decode(Receipt.self, from: data) {
            if let seconds = receipt.timestamps.first, let capture = Timeline.captureDate(seconds, imported: clip.created) {
                date = capture
            } else if receipt.start == nil, let bytes = try? Data(contentsOf: first.appendingPathComponent("packets.bin")),
                      let log = try? JSONDecoder().decode(LiveLog.self, from: bytes) {
                date = log.packets.first?.received ?? date
            }
        }
        return Self(clip: clip, date: date, runs: runs, insights: analysis,
                    analysisRunID: analysisRunID, comment: CommentLink.read(clip, store: store))
    }

    struct Hit: Identifiable {
        let conversation: Conversation
        let run: Transcript
        let match: TranscriptQuery.Match
        var index: Int { match.indices.lowerBound }
        var part: Segment { run.segments[index] }
        var id: String { "\(run.id)-\(index)" }
    }

    func matches(_ text: String) -> [Hit] {
        matches(TranscriptQuery(text))
    }

    func matches(_ query: TranscriptQuery) -> [Hit] {
        runs.flatMap { run -> [Hit] in
            guard !Task.isCancelled else { return [] }
            return query.matches(in: run.segments.map(\.text)).map {
                Hit(conversation: self, run: run, match: $0)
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
