import AppKit
import CryptoKit
import Network
import SwiftUI

enum GoogleAuthorization {
    private struct Token: Decodable {
        let access_token: String
        let refresh_token: String?
    }

    private static func token(_ fields: [String: String]) async throws -> Token {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/token")!)
        request.httpMethod = "POST"
        request.timeoutInterval = 10
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = Data((body.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.userAuthenticationRequired) }
        return try JSONDecoder().decode(Token.self, from: data)
    }

    static func refresh(_ account: Dotmail.Account) async throws -> String {
        try await token(["grant_type": "refresh_token", "refresh_token": account.refreshToken,
                         "client_id": account.clientID, "client_secret": account.clientSecret]).access_token
    }

    static func connect(sender: String, recipient: String, clientID: String, secret: String) async throws {
        let verifier = UUID().uuidString + UUID().uuidString
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let state = UUID().uuidString
        let params = NWParameters.tcp
        params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
        let listener = try NWListener(using: params)
        defer { listener.cancel() }
        let (stream, output) = AsyncThrowingStream<(String, String), Error>.makeStream()
        let queue = DispatchQueue(label: "local.omibench.google-auth")
        listener.stateUpdateHandler = { status in
            if case let .failed(error) = status { output.finish(throwing: error) }
            guard case .ready = status, let port = listener.port else { return }
            let redirect = "http://127.0.0.1:\(port.rawValue)"
            var url = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
            url.queryItems = [
                "client_id": clientID, "redirect_uri": redirect, "response_type": "code",
                "scope": "https://www.googleapis.com/auth/gmail.send", "access_type": "offline",
                "prompt": "consent", "login_hint": sender, "state": state,
                "code_challenge": challenge, "code_challenge_method": "S256"
            ].map { URLQueryItem(name: $0.key, value: $0.value) }
            Task { @MainActor in
                guard let url = url.url, NSWorkspace.shared.open(url) else {
                    output.finish(throwing: URLError(.cannotOpenFile))
                    return
                }
            }
        }
        listener.newConnectionHandler = { connection in
            connection.start(queue: queue)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 8192) { data, _, _, _ in
                guard let data, let line = String(data: data, encoding: .utf8)?.components(separatedBy: "\r\n").first,
                      line.hasPrefix("GET "), let path = line.split(separator: " ").dropFirst().first,
                      let query = URLComponents(string: String(path))?.queryItems,
                      query.first(where: { $0.name == "state" })?.value == state,
                      let port = listener.port else { connection.cancel(); return }
                let code = query.first(where: { $0.name == "code" })?.value
                let response = "HTTP/1.1 200 OK\r\nContent-Type: text/plain\r\nConnection: close\r\n\r\nReturn to Omi Bench."
                connection.send(content: Data(response.utf8), completion: .contentProcessed { _ in connection.cancel() })
                if let code { output.yield((code, "http://127.0.0.1:\(port.rawValue)")) }
                else { output.finish(throwing: URLError(.userAuthenticationRequired)) }
            }
        }
        listener.start(queue: queue)
        let timeout = Task {
            try? await Task.sleep(for: .seconds(180))
            output.finish(throwing: URLError(.timedOut))
        }
        defer { timeout.cancel(); output.finish() }
        for try await (code, redirect) in stream {
            let credentials = try await token(["grant_type": "authorization_code", "client_id": clientID,
                                               "client_secret": secret, "code": code, "code_verifier": verifier,
                                               "redirect_uri": redirect])
            guard let refresh = credentials.refresh_token else { throw URLError(.userAuthenticationRequired) }
            try Dotmail.save(.init(sender: sender, recipient: recipient, clientID: clientID,
                                   clientSecret: secret, refreshToken: refresh))
            return
        }
        throw CancellationError()
    }
}

struct DotmailSettings: View {
    @State private var sender = ""
    @State private var recipient = ""
    @State private var client = ""
    @State private var secret = ""
    @State private var connected = Dotmail.account() != nil
    @State private var connecting = false
    @State private var error: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Dotmail").font(.headline)
            if connected {
                Label("Gmail connected for sending", systemImage: "checkmark.circle")
                Button("Disconnect Gmail") { Dotmail.remove(); connected = false }
            } else {
                Text("Use your ChatGPT sign-in address and your Dot’s private email. Gmail access is limited to sending.")
                TextField("Gmail address", text: $sender)
                TextField("Dotmail address", text: $recipient)
                TextField("Google desktop client ID", text: $client)
                SecureField("Google desktop client secret", text: $secret)
                Button(connecting ? "Waiting for Google…" : "Connect Gmail") {
                    connecting = true
                    Task {
                        defer { connecting = false }
                        do {
                            try await GoogleAuthorization.connect(sender: sender, recipient: recipient, clientID: client, secret: secret)
                            connected = true
                            secret = ""
                        } catch { self.error = error.localizedDescription }
                    }
                }
                .disabled(connecting || client.isEmpty || secret.isEmpty || !valid(sender) || !valid(recipient))
                if let error { Text(error).foregroundStyle(.orange) }
            }
        }.padding(20).frame(width: 440).macPanel()
    }

    private func valid(_ value: String) -> Bool {
        value.wholeMatch(of: #/[A-Za-z0-9._+\-]+@[A-Za-z0-9.\-]+\.[A-Za-z]{2,}/#) != nil
    }
}
