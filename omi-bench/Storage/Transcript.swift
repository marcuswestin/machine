import Foundation

public struct Recording: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public let created: Date
    public let source: String
    public let duration: Double

    public init(id: UUID, created: Date, source: String, duration: Double) {
        self.id = id
        self.created = created
        self.source = source
        self.duration = duration
    }
}

struct TimedText: Codable, Sendable, Equatable {
    let start: Double
    let end: Double
    let text: String
}

public struct Segment: Codable, Sendable, Equatable {
    public let start: Double
    public let end: Double
    public let speaker: String?
    public let text: String
    public let confidence: Double?
    public let event: String?
    // Optional for runs saved before word-level alignment was recorded.
    var units: [TimedText]?

    public init(start: Double, end: Double, speaker: String?, text: String,
                confidence: Double? = nil, event: String? = nil) {
        self.start = start
        self.end = end
        self.speaker = speaker
        self.text = text
        self.confidence = confidence
        self.event = event
    }
}

public struct Transcript: Codable, Identifiable, Sendable, Equatable {
    public let id: UUID
    public let recordingID: UUID
    public let created: Date
    public let engine: String
    public let version: String
    public let duration: Double
    public let elapsed: Double
    public let segments: [Segment]
    public let failure: String?
    public let thermal: String?
    public let memoryBytes: UInt64?

    public init(recording: Recording, engine: String, version: String, elapsed: Double,
                segments: [Segment], failure: String? = nil, thermal: String? = nil,
                memoryBytes: UInt64? = nil) {
        id = UUID()
        recordingID = recording.id
        created = Date()
        duration = recording.duration
        self.engine = engine
        self.version = version
        self.elapsed = elapsed
        self.segments = segments
        self.failure = failure
        self.thermal = thermal
        self.memoryBytes = memoryBytes
    }

    public var lastEnd: Double { segments.map(\.end).max() ?? 0 }
    public var speed: Double { elapsed > 0 ? duration / elapsed : 0 }
    public var speakerCount: Int { Set(segments.compactMap(\.speaker)).count }
    public var turnCount: Int {
        var previous: String?
        var count = 0
        for speaker in segments.compactMap(\.speaker) where speaker != previous {
            count += 1
            previous = speaker
        }
        return count
    }

    // A long tail can also be silence. Flag it for playback and manual review.
    public var needsCoverageReview: Bool { duration - lastEnd > min(5, duration * 0.1) }

    func validate(for recording: Recording) throws {
        guard recording.id == recordingID, duration == recording.duration,
              duration.isFinite, duration > 0, elapsed.isFinite, elapsed >= 0,
              !engine.isEmpty, !version.isEmpty, failure?.isEmpty != true,
              failure != nil || !segments.isEmpty else { throw StoreError.invalidResult }
        var previous = 0.0
        for segment in segments {
            guard segment.start >= previous, segment.end > segment.start,
                  segment.end <= duration, segment.speaker?.isEmpty != true,
                  !segment.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ||
                    segment.event?.isEmpty == false,
                  (0...1).contains(segment.confidence ?? 0) else { throw StoreError.invalidResult }
            if let units = segment.units {
                guard units.allSatisfy({ $0.start >= segment.start && $0.start < $0.end && $0.end <= segment.end }),
                      units.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines) == segment.text
                else { throw StoreError.invalidResult }
            }
            previous = segment.start
        }
    }

    public var markdown: String {
        var lines = ["# \(engine) \(version)", "", "Recording \(recordingID)", "",
                     String(format: "%.2fs audio · %.2fs elapsed · %.2f× · %d speakers · %d turns",
                            duration, elapsed, speed, speakerCount, turnCount), ""]
        if let failure { lines += ["**Failed** — \(failure)", ""] }
        if needsCoverageReview {
            lines += [String(format: "**Review coverage** — last segment ends at %.2fs.", lastEnd), ""]
        }
        for segment in segments {
            let time = String(format: "%.2f–%.2fs", segment.start, segment.end)
            let event = segment.event.map { " [\($0)]" } ?? ""
            lines += ["**\(time) · \(segment.speaker ?? "Unknown")**\(event) \(segment.text)", ""]
        }
        return lines.joined(separator: "\n")
    }
}
