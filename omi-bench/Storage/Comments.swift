import Foundation

struct CommentLink: Codable, Equatable, Sendable {
    let groupID: UUID
    let anchor: SourceRange

    static func read(_ clip: Recording, store: RecordingStore) -> Self? {
        guard clip.source == "Comment" else { return nil }
        let url = store.directory(clip.id).appendingPathComponent("source.json")
        guard let data = try? Data(contentsOf: url),
              let link = try? JSONDecoder().decode(Self.self, from: data),
              link.anchor.recordingID != clip.id,
              link.anchor.start >= 0, link.anchor.start < link.anchor.end else { return nil }
        return link
    }
}

extension RecordingStore {
    func importComment(_ url: URL, on group: SavedGroup, id: UUID = UUID()) throws -> Recording {
        // Choose a single point halfway through the original audio. A later
        // split must not attach the same comment to both resulting groups.
        guard let anchor = group.draft.source(at: group.draft.duration / 2),
              anchor.start < anchor.end, anchor.end <= (try readRecording(anchor.recordingID)).duration
        else { throw StoreError.invalidResult }
        let link = CommentLink(groupID: group.id, anchor: anchor)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return try importAudio(url, source: "Comment", metadata: encoder.encode(link), id: id)
    }
}
