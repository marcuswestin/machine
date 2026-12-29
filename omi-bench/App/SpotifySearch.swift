import AuthenticationServices
import CryptoKit
import Security
import SwiftUI

struct SpotifyTrack: Identifiable, Decodable {
    struct Artist: Decodable { let name: String }
    let id: String
    let name: String
    let artists: [Artist]
    var title: String { name }
    var artist: String { artists.map(\.name).joined(separator: ", ") }
}

@MainActor
final class SpotifySearch: NSObject, ObservableObject, ASWebAuthenticationPresentationContextProviding {
    private struct Token: Decodable {
        let access_token: String
        let refresh_token: String?
        let expires_in: Int
    }
    private struct Results: Decodable {
        struct Tracks: Decodable { let items: [SpotifyTrack] }
        let tracks: Tracks
    }
    private let callback = "omibench://spotify-callback"
    private let key: [String: Any] = [
        kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "local.omibench.spotify",
        kSecAttrAccount as String: "refresh"
    ]
    @Published var clientID = UserDefaults.standard.string(forKey: "spotify.clientID") ?? ""
    @Published var issue: String?
    @Published var connected = false
    private var session: ASWebAuthenticationSession?
    private var access: (token: String, expires: Date)?

    override init() {
        super.init()
        connected = refreshToken != nil
    }

    private var refreshToken: String? {
        var query = key
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else {
            return ASPresentationAnchor(frame: .zero)
        }
        return scene.keyWindow ?? UIWindow(windowScene: scene)
    }

    func authorize() {
        guard session == nil else { return }
        let verifier = UUID().uuidString + UUID().uuidString
        let challenge = Data(SHA256.hash(data: Data(verifier.utf8))).base64EncodedString()
            .replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
        let state = UUID().uuidString
        var url = URLComponents(string: "https://accounts.spotify.com/authorize")!
        url.queryItems = ["response_type": "code", "client_id": clientID, "redirect_uri": callback,
                          "state": state, "code_challenge_method": "S256", "code_challenge": challenge]
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        guard let address = url.url else { return }
        let session = ASWebAuthenticationSession(url: address, callbackURLScheme: "omibench") { [weak self] url, error in
            Task { @MainActor in
                guard let self else { return }
                self.session = nil
                guard let url, url.host == "spotify-callback",
                      let fields = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems,
                      fields.first(where: { $0.name == "state" })?.value == state,
                      let code = fields.first(where: { $0.name == "code" })?.value else {
                    self.issue = error?.localizedDescription ?? "Spotify authorization was incomplete."
                    return
                }
                do {
                    _ = try await self.token(["grant_type": "authorization_code", "code": code,
                                              "redirect_uri": self.callback, "code_verifier": verifier])
                    UserDefaults.standard.set(self.clientID, forKey: "spotify.clientID")
                    self.connected = true
                    self.issue = nil
                } catch { self.issue = error.localizedDescription }
            }
        }
        self.session = session
        session.presentationContextProvider = self
        if !session.start() { self.session = nil; issue = "Could not open Spotify authorization." }
    }

    func disconnect() {
        SecItemDelete(key as CFDictionary)
        access = nil
        connected = false
    }

    private func token(_ fields: [String: String]) async throws -> String {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = fields.merging(["client_id": clientID]) { _, new in new }
            .map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = Data((body.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.userAuthenticationRequired) }
        let token = try JSONDecoder().decode(Token.self, from: data)
        if let refresh = token.refresh_token {
            let attributes = [kSecValueData as String: Data(refresh.utf8)]
            var status = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
            if status == errSecItemNotFound {
                var item = key.merging(attributes) { _, new in new }
                item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                status = SecItemAdd(item as CFDictionary, nil)
            }
            guard status == errSecSuccess else { throw URLError(.cannotWriteToFile) }
        }
        access = (token.access_token, Date().addingTimeInterval(Double(token.expires_in) - 30))
        return token.access_token
    }

    func find(title: String, artist: String?) async throws -> [SpotifyTrack] {
        let bearer: String
        if let access, access.expires > Date() { bearer = access.token }
        else if let refreshToken { bearer = try await token(["grant_type": "refresh_token", "refresh_token": refreshToken]) }
        else { throw NSError(domain: "Spotify", code: 1, userInfo: [NSLocalizedDescriptionKey: "Connect Spotify in Actions first."]) }
        var components = URLComponents(string: "https://api.spotify.com/v1/search")!
        let query = "track:" + title + (artist.map { " artist:" + $0 } ?? "")
        components.queryItems = [URLQueryItem(name: "q", value: query), URLQueryItem(name: "type", value: "track"),
                                 URLQueryItem(name: "limit", value: "5")]
        guard let url = components.url else { throw URLError(.badURL) }
        var request = URLRequest(url: url)
        request.setValue("Bearer " + bearer, forHTTPHeaderField: "Authorization")
        request.timeoutInterval = 8
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        let tracks = try JSONDecoder().decode(Results.self, from: data).tracks.items.filter {
            $0.id.wholeMatch(of: #/[A-Za-z0-9]{22}/#) != nil
        }
        let exact = tracks.filter { track in
            track.title.localizedCaseInsensitiveCompare(title) == .orderedSame &&
            (artist == nil || track.artists.contains { $0.name.localizedCaseInsensitiveCompare(artist ?? "") == .orderedSame })
        }
        return exact.isEmpty ? tracks : exact
    }
}

struct SpotifySettings: View {
    @ObservedObject var search: SpotifySearch
    var body: some View {
        Section("Spotify") {
            if search.connected {
                Button("Disconnect Spotify", role: .destructive) { search.disconnect() }
            } else {
                TextField("Spotify app client ID", text: $search.clientID)
                    .textInputAutocapitalization(.never).autocorrectionDisabled()
                Button("Connect Spotify") { search.authorize() }.disabled(search.clientID.isEmpty)
                Text("Redirect URI  omibench://spotify-callback").font(.caption).textSelection(.enabled)
            }
            if let issue = search.issue { Text(issue).foregroundStyle(.orange) }
        }
    }
}
