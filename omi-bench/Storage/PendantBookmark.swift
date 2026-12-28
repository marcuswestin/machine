import Foundation

struct PendantBookmark: Identifiable, Codable, Equatable, Sendable {
    enum Gesture: String, Codable, Sendable {
        // Older libraries contain these labels. New sequences save a stage.
        case tap
        case hold = "press-hold"
        case stage1 = "Stage 1"
        case stage2 = "Stage 2"
        case stage3 = "Stage 3"
        case stage4 = "Stage 4"

        static func stage(_ number: Int) -> Self {
            switch number {
            case 2: return .stage2
            case 3: return .stage3
            case 4: return .stage4
            default: return .stage1
            }
        }
    }

    let id: UUID
    let device: UUID
    let ring: UInt64?
    let date: Date
    private(set) var gesture: Gesture

    init(device: UUID, ring: UInt64?, date: Date, gesture: Gesture = .tap) {
        id = UUID()
        self.device = device
        self.ring = ring
        self.date = date
        self.gesture = gesture
    }

    func atStage(_ number: Int) -> Self {
        var result = self
        result.gesture = .stage(number)
        return result
    }

    struct Anchor: Equatable {
        let recordingID: UUID
        let offset: Double
        let excerpt: SourceRange

        func belongs(to range: SourceRange) -> Bool {
            recordingID == range.recordingID && range.start <= offset && offset < range.end
        }
    }

    // Place the event at its own timestamp. Never use a clip's import date.
    func anchor(in spans: [TimelineSpan]) -> Anchor? {
        var match: Anchor?
        for span in spans {
            guard let position = span.position, position.device == device,
                  ring == nil || position.ring == ring, let captured = span.date else { continue }
            let source = span.source
            let offset = date.timeIntervalSince(captured)
            guard offset >= 0, offset < source.end - source.start else { continue }
            guard span.issue == nil, span.continuity != .overlap, span.continuity != .uncertain else { return nil }
            let center = source.start + offset
            let excerpt = SourceRange(recordingID: source.recordingID, runID: source.runID,
                                      start: max(source.start, center - 5), end: min(source.end, center + 5))
            let anchor = Anchor(recordingID: source.recordingID, offset: center, excerpt: excerpt)
            if let match, match != anchor { return nil }
            match = anchor
        }
        return match
    }
}

extension RecordingStore {
    private var bookmarksURL: URL { root.appendingPathComponent(".pendant-bookmarks.json") }

    func loadBookmarks() throws -> [PendantBookmark] {
        do {
            let data = try Data(contentsOf: bookmarksURL)
            return try JSONDecoder().decode([PendantBookmark].self, from: data)
        } catch CocoaError.fileReadNoSuchFile {
            return []
        }
    }

    func saveBookmarks(_ bookmarks: [PendantBookmark]) throws {
        let data = try JSONEncoder().encode(bookmarks)
        try data.write(to: bookmarksURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
