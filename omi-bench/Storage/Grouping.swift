import Foundation

// Offsets are seconds in the original recording, even when a group spans clips.
struct SourceRange: Codable, Hashable, Sendable {
    let recordingID: UUID
    let runID: UUID?
    let start: Double
    let end: Double
}

struct RingPosition: Codable, Hashable, Sendable {
    let device: UUID
    let ring: UInt64
    let next: UInt64
    let dropped: UInt64
}

enum Continuity: String, Codable, Sendable {
    case start, contiguous, pause, gap, overlap, uncertain
}

struct TimelineSpan: Codable, Equatable, Sendable {
    let source: SourceRange
    let date: Date?
    let position: RingPosition?
    let continuity: Continuity
    var issue: String? = nil
    var gapRecords: Range<UInt64>? = nil
}

struct SpeechTurn: Codable, Equatable, Sendable {
    let source: SourceRange
    let speaker: String?
    let overlap: Bool
}

// Only covered audio can supply evidence of silence. A failed run is inconclusive.
struct SpeakerEvidence: Sendable {
    var turns: [SpeechTurn] = []
    var covered: [SourceRange] = []

    // An older transcript can have one unsplit line even when the joint
    // diarizer heard several people. Never present that line as the user.
    func hasMultipleSpeakers(in ranges: [SourceRange]) -> Bool {
        let byRecording = Dictionary(grouping: ranges, by: \.recordingID)
        var speakers = Set<String>()
        for turn in turns where !turn.overlap {
            guard let speaker = turn.speaker, byRecording[turn.source.recordingID]?.contains(where: {
                $0.runID == turn.source.runID && $0.start < turn.source.end && turn.source.start < $0.end
            }) == true else { continue }
            speakers.insert(speaker)
            if speakers.count > 1 { return true }
        }
        return false
    }
}

struct CaptureCheck: Codable, Equatable, Sendable {
    let position: RingPosition
    let time: Date
    let muted: Bool
    var idleSeconds: Double? = nil
}

enum GroupKind: String, Codable, Sendable {
    case conversation, monologue
}

extension Collection where Element == SavedGroup {
    func includesConversation(_ run: Transcript) -> Bool {
        contains { group in
            group.draft.kind == .conversation && group.draft.ranges.contains { $0.recordingID == run.recordingID }
        }
    }
}

struct GroupLine: Codable, Equatable, Sendable {
    let source: SourceRange
    let text: String
    let speaker: String?
}

struct GroupDraft: Codable, Equatable, Sendable {
    let kind: GroupKind
    let ranges: [SourceRange]
    let evidence: String
    let segments: [GroupLine]

    // Analysis moments use the group's audio clock. The original ranges
    // remain the authority for playback, including cuts within a recording.
    var analysisSegments: [Segment] {
        var offset = 0.0
        var result: [Segment] = []
        let byClip = Dictionary(grouping: segments, by: \.source.recordingID)
        for range in ranges {
            for line in byClip[range.recordingID] ?? [] where
                line.source.runID == range.runID && line.source.start >= range.start && line.source.end <= range.end {
                result.append(Segment(start: offset + (line.source.start - range.start),
                                      end: offset + (line.source.end - range.start),
                                      speaker: line.speaker, text: line.text))
            }
            offset += range.end - range.start
        }
        return result
    }

    func source(at offset: Double) -> SourceRange? {
        guard offset >= 0 else { return nil }
        var remaining = offset
        for range in ranges {
            let length = range.end - range.start
            if remaining < length {
                return SourceRange(recordingID: range.recordingID, runID: range.runID,
                                   start: range.start + remaining, end: range.end)
            }
            remaining -= length
        }
        return nil
    }

    func playback(for moment: Moment) -> [SourceRange] {
        var offset = 0.0
        var result: [SourceRange] = []
        for range in ranges {
            let next = offset + (range.end - range.start)
            let lower = max(offset, moment.start)
            let upper = min(next, moment.end)
            // Original WAV files are normalized to 16 kHz.
            if upper - lower >= 1.0 / 16_000 {
                let start = range.start + (lower - offset)
                let end = min(range.end, range.start + (upper - offset))
                result.append(SourceRange(recordingID: range.recordingID, runID: range.runID,
                                          start: start, end: end))
            }
            offset = next
            if offset >= moment.end { break }
        }
        return result
    }
}

struct CurrentStretch: Identifiable, Codable, Equatable, Sendable {
    let kind: GroupKind?
    let ranges: [SourceRange]
    let lines: [GroupLine]
    var id: SourceRange { ranges[0] }
}

// A display-only snapshot. The next refresh still verifies the original
// packets and recomputes the timeline before using it for analysis.
struct CurrentSnapshot: Codable, Equatable, Sendable {
    let stretches: [CurrentStretch]
    let spans: [TimelineSpan]

    init(stretches: [CurrentStretch], spans: [TimelineSpan]) {
        self.stretches = stretches
        let ids = Set(stretches.flatMap(\.ranges).map(\.recordingID))
        self.spans = spans.filter { ids.contains($0.source.recordingID) }
    }

    private static func path(_ store: RecordingStore) -> URL {
        store.root.appendingPathComponent(".current.json")
    }

    func save(to store: RecordingStore) throws {
        try JSONEncoder().encode(self).write(to: Self.path(store), options: .atomic)
    }

    static func load(from store: RecordingStore) -> Self? {
        guard let data = try? Data(contentsOf: path(store)),
              let saved = try? JSONDecoder().decode(Self.self, from: data),
              saved.stretches.allSatisfy({ !$0.ranges.isEmpty }) else { return nil }
        return saved
    }
}

struct Grouping: Sendable {
    let completed: [GroupDraft]
    let stretches: [CurrentStretch]
    var current: [SourceRange] { stretches.flatMap(\.ranges) }
    var lines: [GroupLine] { stretches.flatMap(\.lines) }
    let deadline: Date?
    let pendingReview: Set<SourceRange>
}
