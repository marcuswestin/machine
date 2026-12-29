import Foundation
import Security

enum Dotmail {
    struct Account: Codable {
        let sender: String
        let recipient: String
        let clientID: String
        let clientSecret: String
        let refreshToken: String
    }

    private static var key: [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.omibench.mac",
         kSecAttrAccount as String: "Dotmail"]
    }

    static func account() -> Account? {
        var query = key
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return try? JSONDecoder().decode(Account.self, from: data)
    }

    static func save(_ account: Account) throws {
        let data = try JSONEncoder().encode(account)
        let attributes = [kSecValueData as String: data]
        var result = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
        if result == errSecItemNotFound {
            let item = key.merging(attributes) { _, new in new }
            result = SecItemAdd(item as CFDictionary, nil)
        }
        guard result == errSecSuccess else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(result)) }
    }

    static func remove() { SecItemDelete(key as CFDictionary) }

    static func send(_ command: MacCommand) async -> MacCommand.Result {
        let id = command.id
        guard let account = account() else {
            return .init(id: id, status: .failed, detail: "Set up Dotmail and Gmail in Mac Settings first.")
        }
        let instruction: String
        switch command.operation {
        case .askDot(let request): instruction = request
        case .prepareOrder(let order):
            instruction = """
            Prepare this order in the requested delivery service. Stop at the cart. Do not place the order,
            pay, or authorize payment. Reply with a link to the prepared cart, items, fees and total.
            If details are missing, ask me. My order request is: \(order)
            """
        default: return .init(id: id, status: .failed, detail: "Invalid Dot request.")
        }
        guard instruction.count <= 1500, !instruction.isEmpty else {
            return .init(id: id, status: .failed, detail: "The Dot request is empty or too long.")
        }
        do {
            let token = try await GoogleAuthorization.refresh(account)
            guard command.current else { return .init(id: id, status: .failed, detail: "The request expired.") }
            let message = email(account, id: id, date: command.given, instruction: instruction)
            var request = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/messages/send")!)
            request.setValue("Bearer " + token, forHTTPHeaderField: "Authorization")
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpMethod = "POST"
            request.timeoutInterval = 12
            request.httpBody = try JSONEncoder().encode(["raw": message])
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let http = response as? HTTPURLResponse, http.statusCode == 200,
                  let receipt = try? JSONDecoder().decode(Receipt.self, from: data), !receipt.id.isEmpty else {
                return .init(id: id, status: .failed, detail: "Gmail rejected the request. Check the connected account.")
            }
            return .init(id: id, status: .accepted, detail: "Sent to Dotmail. Check your email for Dot’s reply.")
        } catch {
            return .init(id: id, status: .unconfirmed, detail: "Could not confirm the Dotmail handoff. Check Gmail before retrying.")
        }
    }

    private struct Receipt: Decodable { let id: String }

    static func email(_ account: Account, id: UUID, date: Date, instruction: String) -> String {
        let body = "Request ID: \(id.uuidString)\nTime: \(date.ISO8601Format())\n\n\(instruction)"
        let encoded = Data(body.utf8).base64EncodedString(options: [.lineLength76Characters, .endLineWithCarriageReturn, .endLineWithLineFeed])
        let message = ["From: \(account.sender)", "To: \(account.recipient)", "Subject: Omi Bench request \(id.uuidString)",
                       "MIME-Version: 1.0", "Content-Type: text/plain; charset=utf-8",
                       "Content-Transfer-Encoding: base64", "", encoded].joined(separator: "\r\n")
        return Data(message.utf8).base64EncodedString().replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
}
