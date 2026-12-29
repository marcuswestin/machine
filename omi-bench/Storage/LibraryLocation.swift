import Foundation

enum LibraryPage: String, Codable, Hashable {
    case status, pendant, models, voices, mac, actions
}

enum LibraryRoute: Hashable, Codable {
    case group(id: UUID?, focus: SourceRange?, momentIndex: Int?)
    case recording(id: UUID, focus: SourceRange?)
    case page(LibraryPage)
}

struct LibraryLocation: Codable, Equatable {
    // Preserve existing tab IDs so saved stacks survive the new visual order.
    static let current = 3
    var tab = Self.current
    var paths: [[LibraryRoute]] = [[], [], [], []]
    var query = ""
    var topic: String?
    var filter: BrowseIndex.Filter = .all
    var showStorage = false

    init() {}

    init(data: Data?) {
        guard let data, let saved = try? JSONDecoder().decode(Self.self, from: data) else { return }
        self = saved
    }

    func encoded() -> Data? {
        try? JSONEncoder().encode(self)
    }

    func restored(items: [Conversation], groups: [SavedGroup]) -> Self {
        var result = Self()
        if result.paths.indices.contains(tab) { result.tab = tab }
        result.query = query
        result.filter = filter
        result.showStorage = showStorage
        if let topic, BrowseIndex(items: items, groups: groups, spans: []).topics.contains(topic) {
            result.topic = topic
        }

        var savedPaths = paths
        if savedPaths.count == 3, case .group(id: nil, focus: _, momentIndex: _)? = savedPaths[0].first {
            savedPaths.append(Array(savedPaths[0].dropFirst()))
            savedPaths[0] = []
            if tab == 0 { result.tab = Self.current }
        } else if savedPaths.count == 3 && tab == 0 && savedPaths[0].isEmpty {
            result.tab = Self.current
        }
        for index in result.paths.indices where savedPaths.indices.contains(index) {
            for route in savedPaths[index] {
                guard let valid = route.restored(tab: index, after: result.paths[index],
                                                 items: items, groups: groups) else { break }
                result.paths[index].append(valid)
            }
        }
        return result
    }
}

private extension LibraryRoute {
    func restored(tab: Int, after path: [Self], items: [Conversation], groups: [SavedGroup]) -> Self? {
        switch self {
        case .group(let id, let focus, let momentIndex):
            guard path.isEmpty, tab == 0 || tab == 1, let id else { return nil }
            guard let group = groups.first(where: { $0.id == id }) else { return nil }
            guard let focus, let item = items.first(where: { $0.id == focus.recordingID }),
                  let run = item.run(containing: focus) else {
                return .group(id: id, focus: nil, momentIndex: nil)
            }
            // A revision can reorder moments. Check the original audio before
            // using the saved index to scroll to the matching row.
            if let momentIndex, let events = group.insights?.events, events.indices.contains(momentIndex),
               group.draft.playback(for: events[momentIndex]).first == focus {
                return self
            }
            let line = group.draft.segments.contains { $0.source == focus }
            let comment = item.isComment(on: group) && run.segments.contains {
                $0.start == focus.start && $0.end == focus.end
            }
            return .group(id: id, focus: line || comment ? focus : nil, momentIndex: nil)

        case .recording(let id, let focus):
            guard let item = items.first(where: { $0.id == id }) else { return nil }
            switch path.last {
            case nil, .group(id: nil, focus: _, momentIndex: _), .page(.status): break
            case .group(let groupID, _, _):
                guard let group = groups.first(where: { $0.id == groupID }),
                      item.isComment(on: group) || group.draft.ranges.contains(where: { $0.recordingID == id })
                else { return nil }
            default: return nil
            }
            guard let focus, let run = item.run(containing: focus) else {
                return .recording(id: id, focus: nil)
            }
            let line = run.segments.contains { $0.start < focus.end && focus.start < $0.end }
            let moment = item.analysisRunID == run.id && item.insights?.events.contains {
                $0.start == focus.start && $0.end == focus.end
            } == true
            return line || moment ? self : .recording(id: id, focus: nil)

        case .page:
            return path.contains { if case .page = $0 { return true }; return false } ? nil : self
        }
    }
}

private extension Conversation {
    func run(containing focus: SourceRange) -> Transcript? {
        guard focus.recordingID == id, focus.start >= 0, focus.start < focus.end,
              focus.end <= clip.duration else { return nil }
        return runs.first { $0.id == focus.runID && $0.failure == nil }
    }
}
