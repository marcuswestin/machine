import Foundation

struct MacCommand: Codable, Equatable, Sendable {
    enum Operation: Codable, Equatable, Sendable {
        case playTrack(String)
        case openApp(String)
        case askDot(String)
        case prepareOrder(String)
    }

    let id: UUID
    let given: Date
    let operation: Operation

    var current: Bool {
        let age = Date().timeIntervalSince(given)
        return age >= -5 && age < 60
    }

    struct Result: Codable, Sendable, Equatable {
        let id: UUID
        let status: Status
        let detail: String
        enum Status: String, Codable, Sendable { case accepted, completed, failed, unconfirmed }
    }
}
