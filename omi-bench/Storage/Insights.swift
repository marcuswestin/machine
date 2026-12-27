import Foundation

struct Moment: Codable, Sendable, Equatable {
    let title: String
    let start: Double
    let end: Double
}

struct Insights: Codable, Sendable, Equatable {
    let summary: String
    let topics: [String]
    let events: [Moment]

    func validate(duration: Double) throws {
        guard !summary.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              topics.allSatisfy({ !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }),
              events.allSatisfy({ moment in
                  !moment.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
                  moment.start >= 0 && moment.start < moment.end && moment.end <= duration
              }) else { throw StoreError.invalidResult }
    }
}

extension RecordingStore {
    // A sibling sidecar lets a run publish before analysis finishes. A later
    // publication copies only the missing sidecar and preserves the run.
    private func insightsURL(for transcript: Transcript) -> URL {
        directory(transcript.recordingID).appendingPathComponent("\(transcript.id).insights.json")
    }

    func saveInsights(_ insights: Insights, for transcript: Transcript) throws {
        let run = directory(transcript.recordingID).appendingPathComponent(transcript.id.uuidString)
        let data = try Data(contentsOf: run.appendingPathComponent("transcript.json"))
        let saved = try JSONDecoder().decode(Transcript.self, from: data)
        guard saved == transcript, saved.failure == nil else { throw StoreError.invalidResult }
        try insights.validate(duration: saved.duration)
        let destination = insightsURL(for: transcript)
        if files.fileExists(atPath: destination.path) {
            guard try self.insights(for: transcript) == insights else { throw StoreError.conflict }
            return
        }
        let stage = destination.deletingLastPathComponent().appendingPathComponent(".\(UUID()).partial")
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(insights).write(to: stage)
        try commit(stage, as: destination)
        NotificationCenter.default.post(name: Self.changed, object: transcript.recordingID)
    }

    func insights(for transcript: Transcript) throws -> Insights? {
        let url = insightsURL(for: transcript)
        guard files.fileExists(atPath: url.path) else { return nil }
        let result = try JSONDecoder().decode(Insights.self, from: Data(contentsOf: url))
        try result.validate(duration: transcript.duration)
        return result
    }
}
