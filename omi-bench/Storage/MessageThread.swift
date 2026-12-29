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

struct MessageThread {
    struct Message: Sendable {
        let source: SourceRange
        let text: String
        let name: String
        let participant: Int?
    }

    let messages: [Message]
    let isMultiSpeaker: Bool

    init(lines: [GroupLine], multipleParticipants: Bool = false) {
        self.init(lines: lines, labels: [:], multipleParticipants: multipleParticipants)
    }

    init(run: Transcript, names: [String: String] = [:], multipleParticipants: Bool = false) {
        let lines = run.segments.map { part in
            GroupLine(source: SourceRange(recordingID: run.recordingID, runID: run.id,
                                          start: part.start, end: part.end),
                      text: part.text, speaker: part.speaker)
        }
        let labels = run.aliases.merging(names) { _, name in name }
        self.init(lines: lines, labels: labels, multipleParticipants: multipleParticipants)
    }

    private init(lines: [GroupLine], labels: [String: String], multipleParticipants: Bool) {
        // Assign positions across the full thread before taking any preview.
        // A display name can change or be shared by distinct speakers.
        var positions = [String: Int]()
        for speaker in lines.compactMap(\.speaker) where positions[speaker] == nil {
            positions[speaker] = positions.count
        }
        let multi = multipleParticipants || positions.count > 1
        isMultiSpeaker = multi
        messages = lines.map { line in
            guard let speaker = line.speaker else {
                return Message(source: line.source, text: line.text,
                               name: multi ? "Unknown" : "You", participant: multi ? nil : 0)
            }
            return Message(source: line.source, text: line.text,
                           name: labels[speaker] ?? speaker, participant: positions[speaker])
        }
    }
}
