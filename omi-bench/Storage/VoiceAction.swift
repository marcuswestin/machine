import Foundation

enum ActionTarget: String, Codable, Sendable {
    case automatic = "Automatic"
    case phone = "iPhone"
    case nearby = "Nearby Mac"
    case home = "Home Mac"
}

enum DeliveryService: String, Codable, CaseIterable, Sendable {
    case doorDash = "DoorDash"
    case uberEats = "Uber Eats"
}

enum VoiceCommand: Codable, Equatable, Sendable {
    case spotify(title: String, artist: String?, target: ActionTarget)
    case openApp(name: String, target: ActionTarget)
    case askDot(request: String)
    case orderFood(service: DeliveryService?, restaurant: String?, items: String)

    var label: String {
        switch self {
        case .spotify: "Play Spotify"
        case .openApp: "Open an app"
        case .askDot: "Ask my Dot"
        case .orderFood: "Order food"
        }
    }

    static func interpret(_ speech: String) -> VoiceCommand? {
        var text = speech.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        text = text.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        guard !text.isEmpty, text.count <= 1024 else { return nil }
        if let prefix = text.firstMatch(of: #/(?i)^(?:please )?(?:ask|tell|message) (?:my )?(?:codex )?dot (?:to )?/#) {
            let request = String(text[prefix.range.upperBound...])
            return request.isEmpty ? nil : .askDot(request: request)
        }
        if let prefix = text.firstMatch(of: #/(?i)^(?:please )?(?:order|get me|order me) /#) {
            var order = String(text[prefix.range.upperBound...])
            var service: DeliveryService?
            if let ending = order.firstMatch(of: #/(?i) (?:on|via|using|through|with) (door ?dash|uber(?: eats)?)$/#) {
                service = ending.1.lowercased().hasPrefix("door") ? .doorDash : .uberEats
                order.removeSubrange(ending.range)
            }
            if let source = order.firstMatch(of: #/(?i) from (.+)$/#) {
                order.removeSubrange(source.range)
                return order.isEmpty ? nil : .orderFood(service: service, restaurant: String(source.1), items: order)
            }
            return order.isEmpty ? nil : .orderFood(service: service, restaurant: nil, items: order)
        }
        var target = ActionTarget.automatic
        if let ending = text.firstMatch(of: #/(?i) on (?:my |the )?(home mac|nearby mac|local mac|laptop|macbook|iphone|phone|mac)$/#) {
            switch ending.1.lowercased() {
            case "home mac": target = .home
            case "iphone", "phone": target = .phone
            default: target = .nearby
            }
            text.removeSubrange(ending.range)
        }
        if let app = text.wholeMatch(of: #/(?i)(?:please )?(?:open|launch|start) (.+)/#) {
            return .openApp(name: String(app.1), target: target)
        }
        guard let song = text.wholeMatch(of: #/(?i)(?:please )?play (.+)/#) else { return nil }
        let query = String(song.1).replacingOccurrences(of: #"(?i) (?:on|in) spotify$"#, with: "", options: .regularExpression)
        if let track = query.wholeMatch(of: #/(?i)(.+?) by (.+)/#) {
            return .spotify(title: String(track.1), artist: String(track.2), target: target)
        }
        return .spotify(title: query, artist: nil, target: target)
    }
}

struct VoiceAction: Identifiable, Codable, Equatable, Sendable {
    enum Status: String, Codable, Sendable {
        case listening = "Listening"
        case recognizing = "Recognizing"
        case dispatching = "Running"
        case needsInput = "Needs input"
        case handedOff = "Handed off"
        case completed = "Completed"
        case failed = "Failed"
        case cancelled = "Cancelled"
    }

    let id: UUID
    let given: Date
    let marker: PendantBookmark?
    var audio: [SourceRange] = []
    var ringStart: UInt64?
    var ringEnd: UInt64?
    var tapOffset: Double?
    var link: URL?
    var transcript = ""
    var command: VoiceCommand?
    var target: String?
    var status: Status = .listening
    var detail = ""
    var recognized: Date?
    var dispatched: Date?
    var finished: Date?

    init(marker: PendantBookmark? = nil) {
        self.marker = marker
        id = marker?.id ?? UUID()
        given = marker?.date ?? Date()
    }

    var expired: Bool { Date().timeIntervalSince(given) > 60 }

    static func request(in words: [Segment], at tap: Double) -> String? {
        var phrases = [[Segment]]()
        for word in words {
            if let previous = phrases.last?.last, word.start - previous.end < 0.7 {
                phrases[phrases.count - 1].append(word)
            } else { phrases.append([word]) }
        }
        let candidates = phrases.compactMap { phrase -> (String, Double)? in
            guard let first = phrase.first, let last = phrase.last else { return nil }
            let distance = max(0, first.start - tap, tap - last.end)
            guard distance < 3 else { return nil }
            let text = phrase.map(\.text).joined(separator: " ")
            guard VoiceCommand.interpret(text) != nil else { return nil }
            return (text, distance)
        }.sorted { $0.1 < $1.1 }
        if candidates.count > 1, candidates[1].1 - candidates[0].1 < 0.5 { return nil }
        return candidates.first?.0
    }
}

extension RecordingStore {
    private var actionFolder: URL { root.appendingPathComponent(".actions", isDirectory: true) }

    func actionAudio(_ action: UUID) -> URL {
        actionFolder.appendingPathComponent(action.uuidString + ".wav")
    }

    func saveAction(_ action: VoiceAction) throws {
        try files.createDirectory(at: actionFolder, withIntermediateDirectories: true)
        let url = actionFolder.appendingPathComponent(action.id.uuidString)
        try JSONEncoder().encode(action).write(to: url, options: .atomic)
    }

    func loadActions() throws -> [VoiceAction] {
        guard files.fileExists(atPath: actionFolder.path) else { return [] }
        return try children(actionFolder).compactMap { url in
            guard let id = UUID(uuidString: url.lastPathComponent) else { return nil }
            let action = try JSONDecoder().decode(VoiceAction.self, from: Data(contentsOf: url))
            guard id == action.id else { throw StoreError.conflict }
            return action
        }.sorted { $0.given > $1.given }
    }
}
