import CryptoKit
import Foundation
import Network

/// The state of the Bonjour search used by `MacLinkClient`.
public enum MacLinkDiscoveryStatus: Sendable, Equatable {
    case searching
    case found
    case unavailable
}

public struct MacWorkerStatus: Codable, Sendable {
    let activity: String
    let pending: Int
    let processed: Int
    let challenge: UUID
    var ready: Bool? = nil
}

/// The latest pendant state known by the paired iPhone.
///
/// This is sent only inside the authenticated Mac Link status request. It
/// intentionally contains no device identifiers or credentials.
public struct MacPendantStatus: Codable, Sendable, Equatable {
    public let charge: Int?
    public let charging: Bool?
    public let connected: Bool
    public let freePercent: Int?
    public let pending: UInt64?
    public let releaseEnabled: Bool

    public init(charge: Int?, charging: Bool?, connected: Bool, freePercent: Int?, pending: UInt64?, releaseEnabled: Bool) {
        self.charge = charge
        self.charging = charging
        self.connected = connected
        self.freePercent = freePercent
        self.pending = pending
        self.releaseEnabled = releaseEnabled
    }
}

public enum MacLinkError: LocalizedError, Sendable, Equatable {
    case invalidSecret
    case unavailable
    case timedOut
    case disconnected
    case invalidMessage
    case messageTooLarge
    case invalidAudio
    case invalidTranscript

    public var errorDescription: String? {
        switch self {
        case .invalidSecret: "The Mac Link pairing secret is invalid."
        case .unavailable: "No Mac Link server was found."
        case .timedOut: "The Mac Link operation timed out."
        case .disconnected: "The Mac Link connection was interrupted."
        case .invalidMessage: "The Mac Link message was invalid."
        case .messageTooLarge: "The Mac Link message exceeded the safety limit."
        case .invalidAudio: "The Mac Link audio file was invalid."
        case .invalidTranscript: "The Mac Link transcript was invalid."
        }
    }
}

enum MacLinkWire {
    static let tunnelPort: NWEndpoint.Port = 47279
    static let setupRequest = Data("Omi Bench setup key".utf8)

    static func parameters(nearby: Bool) -> NWParameters {
        let parameters = NWParameters.tcp
        parameters.includePeerToPeer = nearby
        return parameters
    }
    static let service = "_omibench._tcp"
    static let phone = "Omi Bench iPhone"
    static let setup = "Omi Bench setup "
    static let maxAudio = 128 * 1024 * 1024
    // JSON base64 expands the audio by roughly one third, plus metadata and GCM overhead.
    static let maxMessage = maxAudio + maxAudio / 2 + 4 * 1024 * 1024
    static let discoveryTimeout: Duration = .seconds(2)
    static let exchangeTimeout: Duration = .seconds(60)

    // A short setup code authorizes enrollment. The persistent transfer key
    // is delivered only inside a fresh encrypted exchange.
    struct Enrollment: Codable {
        let publicKey: Data
        let challenge: Data
    }

    struct Credentials: Codable {
        let challenge: UUID
        let secret: String
    }

    static func enrollmentKey(_ local: Curve25519.KeyAgreement.PrivateKey, remote: Data, code: String) throws -> SymmetricKey {
        let peer = try Curve25519.KeyAgreement.PublicKey(rawRepresentation: remote)
        let shared = try local.sharedSecretFromKeyAgreement(with: peer)
        return shared.hkdfDerivedSymmetricKey(using: SHA256.self, salt: Data(code.utf8),
                                              sharedInfo: Data("Omi Bench enrollment".utf8), outputByteCount: 32)
    }

    // Distinguish paired workers without advertising the secret itself.
    static func serviceName(_ secret: String) -> String {
        let suffix = SHA256.hash(data: Data(secret.utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        return "Omi Bench " + suffix
    }

    struct Request: Codable, Sendable {
        let recording: Recording?
        let audio: Data
        var challenge: UUID? = nil
        var disconnect: Bool? = nil
        var status: Bool? = nil
        var pendant: MacPendantStatus? = nil
        var command: MacCommand? = nil
        var commandStatus: UUID? = nil
        var urgent: Bool? = nil
    }

    static func key(_ secret: String) throws -> SymmetricKey {
        let bytes = Data(secret.utf8)
        guard bytes.count >= 16 else { throw MacLinkError.invalidSecret }
        return SymmetricKey(data: SHA256.hash(data: bytes))
    }

    static func seal<T: Encodable>(_ value: T, key: SymmetricKey) throws -> Data {
        let plain = try JSONEncoder().encode(value)
        let box = try AES.GCM.seal(plain, using: key)
        guard let combined = box.combined else { throw MacLinkError.invalidMessage }
        return combined
    }

    static func open<T: Decodable>(_ data: Data, as type: T.Type, key: SymmetricKey) throws -> T {
        guard data.count <= maxMessage else { throw MacLinkError.messageTooLarge }
        do {
            return try JSONDecoder().decode(type, from: AES.GCM.open(AES.GCM.SealedBox(combined: data), using: key))
        } catch let error as MacLinkError { throw error }
        catch { throw MacLinkError.invalidMessage }
    }

    static func frame(_ payload: Data) throws -> Data {
        guard payload.count <= maxMessage else { throw MacLinkError.messageTooLarge }
        var result = Data()
        var size = UInt32(payload.count).bigEndian
        withUnsafeBytes(of: &size) { result.append(contentsOf: $0) }
        result.append(payload)
        return result
    }
}

// Discovery carries no pairing code or audio. A setup advertisement is
// visible only while the device is available for pairing.
enum MacPairingDiscovery {
    static func nearby(phone: Bool) -> AsyncStream<Bool> {
        AsyncStream { continuation in
            let queue = DispatchQueue(label: "com.omi.bench.pairing")
            let browser = NWBrowser(for: .bonjour(type: MacLinkWire.service, domain: nil), using: .tcp)
            let listener = phone ? try? NWListener(using: .tcp, on: .any) : nil
            listener?.service = NWListener.Service(name: MacLinkWire.phone, type: MacLinkWire.service)
            listener?.newConnectionHandler = { $0.cancel() }
            listener?.start(queue: queue)
            browser.browseResultsChangedHandler = { results, _ in
                let available = results.contains { result in
                    guard case let .service(name, _, _, _) = result.endpoint else { return false }
                    return phone ? name.hasPrefix(MacLinkWire.setup) : name.hasPrefix(MacLinkWire.phone)
                }
                continuation.yield(available)
            }
            browser.stateUpdateHandler = { state in
                if case .failed = state { continuation.finish() }
            }
            continuation.onTermination = { _ in
                browser.cancel()
                listener?.cancel()
            }
            browser.start(queue: queue)
        }
    }
}

private final class MacLinkOnce: @unchecked Sendable {
    private let lock = NSLock()
    private var completed = false
    func run(_ action: () -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard !completed else { return }
        completed = true
        action()
    }
}

private final class MacLinkConnection: @unchecked Sendable {
    let connection: NWConnection
    init(_ connection: NWConnection) { self.connection = connection }

    func receiveFrame() async throws -> Data {
        let header = try await receive(count: 4)
        guard header.count == 4 else { throw MacLinkError.disconnected }
        let size = header.reduce(UInt32(0)) { ($0 << 8) | UInt32($1) }
        guard size > 0, Int(size) <= MacLinkWire.maxMessage else { throw MacLinkError.messageTooLarge }
        return try await receive(count: Int(size))
    }

    private func receive(count: Int) async throws -> Data {
        try await withCheckedThrowingContinuation { continuation in
            var collected = Data()
            func next() {
                connection.receive(minimumIncompleteLength: 1, maximumLength: count - collected.count) { data, _, complete, error in
                    if let error { continuation.resume(throwing: error); return }
                    if let data { collected.append(data) }
                    if collected.count == count { continuation.resume(returning: collected) }
                    else if complete { continuation.resume(throwing: MacLinkError.disconnected) }
                    else { next() }
                }
            }
            next()
        }
    }
}

public final class MacLinkServer: @unchecked Sendable {
    private let secret: String
    private var setupCode: String?
    private let setupKey = Curve25519.KeyAgreement.PrivateKey()
    private var lastEnrollment = Date.distantPast
    private var paired = false
    private let key: SymmetricKey
    private let serviceName: String
    private let transcribe: @Sendable (URL, Recording) async throws -> Transcript
    private let pairingChanged: @Sendable (Bool) async -> Void
    private let status: @Sendable (UUID) async -> MacWorkerStatus?
    private let pendantChanged: @Sendable (MacPendantStatus) async -> Void
    private let execute: @Sendable (MacCommand) async -> MacCommand.Result
    private let lookup: @Sendable (UUID) async -> MacCommand.Result
    private let recognize: (@Sendable (URL, Recording) async throws -> Transcript)?
    private let queue = DispatchQueue(label: "com.omi.bench.mac-link")
    private var listener: NWListener?
    private var temporaryFiles = Set<URL>()
    private let temporaryFilesLock = NSLock()

    init(secret: String, setupCode: String? = nil, pairingChanged: @escaping @Sendable (Bool) async -> Void = { _ in },
                status: @escaping @Sendable (UUID) async -> MacWorkerStatus? = { _ in nil },
                pendantChanged: @escaping @Sendable (MacPendantStatus) async -> Void = { _ in },
                execute: @escaping @Sendable (MacCommand) async -> MacCommand.Result = {
                    .init(id: $0.id, status: .failed, detail: "Actions unavailable")
                },
                lookup: @escaping @Sendable (UUID) async -> MacCommand.Result = {
                    .init(id: $0, status: .unconfirmed, detail: "No result available")
                },
                recognize: (@Sendable (URL, Recording) async throws -> Transcript)? = nil,
                transcribe: @escaping @Sendable (URL, Recording) async throws -> Transcript) throws {
        self.secret = secret
        self.setupCode = setupCode
        key = try MacLinkWire.key(secret)
        serviceName = MacLinkWire.serviceName(secret)
        self.transcribe = transcribe
        self.pairingChanged = pairingChanged
        self.status = status
        self.pendantChanged = pendantChanged
        self.execute = execute
        self.lookup = lookup
        self.recognize = recognize
    }

    public func start(paired: Bool = false, fixedPort: Bool = false) throws {
        guard listener == nil else { return }
        self.paired = paired
        let listener = try NWListener(using: MacLinkWire.parameters(nearby: true),
                                      on: fixedPort ? MacLinkWire.tunnelPort : .any)
        listener.service = service(paired: paired)
        listener.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.stop() }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        self.listener = listener
        listener.start(queue: queue)
    }

    private func service(paired: Bool) -> NWListener.Service {
        let setup = setupCode == nil ? serviceName : setupKey.publicKey.rawRepresentation.base64EncodedString()
        return NWListener.Service(name: paired ? serviceName : MacLinkWire.setup + setup, type: MacLinkWire.service)
    }

    func advertise(paired: Bool, newCode: String) {
        queue.async {
            self.paired = paired
            self.setupCode = paired ? nil : newCode
            self.listener?.service = self.service(paired: paired)
        }
    }

    public func stop() {
        listener?.cancel()
        listener = nil
        clearTemporaryFiles()
    }

    private func addTemporaryFile(_ url: URL) {
        temporaryFilesLock.lock(); temporaryFiles.insert(url); temporaryFilesLock.unlock()
    }

    private func removeTemporaryFile(_ url: URL) {
        temporaryFilesLock.lock(); temporaryFiles.remove(url); temporaryFilesLock.unlock()
    }

    private func clearTemporaryFiles() {
        temporaryFilesLock.lock()
        let files = temporaryFiles
        temporaryFiles.removeAll()
        temporaryFilesLock.unlock()
        for file in files { try? FileManager.default.removeItem(at: file) }
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        let link = MacLinkConnection(connection)
        Task { [weak self] in
            guard let self else { return }
            defer { connection.cancel() }
            do {
                let data = try await link.receiveFrame()
                if data == MacLinkWire.setupRequest {
                    guard queue.sync(execute: { !self.paired && self.setupCode != nil }) else { throw MacLinkError.unavailable }
                    try await sendFrame(setupKey.publicKey.rawRepresentation, on: connection)
                    return
                }
                if data.first == 0x7b, data.count < 512,
                   let enrollment = try? JSONDecoder().decode(MacLinkWire.Enrollment.self, from: data) {
                    try await enroll(enrollment, on: connection)
                    return
                }
                let request = try MacLinkWire.open(data, as: MacLinkWire.Request.self, key: key)
                if request.command != nil || request.commandStatus != nil {
                    guard request.recording == nil, request.audio.isEmpty, request.challenge == nil,
                          queue.sync(execute: { self.paired }) else { throw MacLinkError.unavailable }
                    if let command = request.command, request.commandStatus == nil {
                        try await reply(await execute(command), on: connection)
                    } else if let id = request.commandStatus, request.command == nil {
                        try await reply(await lookup(id), on: connection)
                    } else { throw MacLinkError.invalidMessage }
                    return
                }
                if let challenge = request.challenge, request.recording == nil, request.audio.isEmpty {
                    if request.status == true {
                        if let pendant = request.pendant {
                            await pendantChanged(pendant)
                        }
                        guard let result = await status(challenge) else { throw MacLinkError.unavailable }
                        try await reply(result, on: connection)
                        return
                    }
                    await pairingChanged(request.disconnect != true)
                    try await reply(challenge, on: connection)
                    return
                }
                guard let recording = request.recording, request.audio.count > 0, request.audio.count <= MacLinkWire.maxAudio,
                      recording.duration.isFinite, recording.duration > 0 else { throw MacLinkError.invalidAudio }
                await pairingChanged(true)
                let url = FileManager.default.temporaryDirectory.appendingPathComponent("omi-link-\(UUID().uuidString).wav")
                try request.audio.write(to: url, options: [.atomic])
                addTemporaryFile(url)
                defer {
                    removeTemporaryFile(url)
                    try? FileManager.default.removeItem(at: url)
                }
                let handler = request.urgent == true ? recognize ?? transcribe : transcribe
                let transcript = try await handler(url, recording)
                try transcript.validate(for: recording)
                try await reply(transcript, on: connection)
            } catch { connection.cancel() }
        }
    }

    private func enroll(_ request: MacLinkWire.Enrollment, on connection: NWConnection) async throws {
        let code: String? = queue.sync {
            guard !paired, Date().timeIntervalSince(lastEnrollment) >= 1 else { return nil }
            lastEnrollment = Date()
            return setupCode
        }
        guard let setupCode = code else { throw MacLinkError.unavailable }
        let ephemeral = try MacLinkWire.enrollmentKey(setupKey, remote: request.publicKey, code: setupCode)
        let challenge = try MacLinkWire.open(request.challenge, as: UUID.self, key: ephemeral)
        let credentials = MacLinkWire.Credentials(challenge: challenge, secret: secret)
        try await reply(credentials, on: connection, using: ephemeral)
    }

    private func reply<T: Encodable>(_ value: T, on connection: NWConnection, using override: SymmetricKey? = nil) async throws {
        try await sendFrame(MacLinkWire.seal(value, key: override ?? key), on: connection)
    }

    private func sendFrame(_ data: Data, on connection: NWConnection) async throws {
        let payload = try MacLinkWire.frame(data)
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: payload, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }
}

public final class MacLinkClient: @unchecked Sendable {
    private let host: String?
    private let key: SymmetricKey
    private let serviceName: String
    public var onDiscoveryStatus: (@Sendable (MacLinkDiscoveryStatus) -> Void)?

    public init(secret: String, host: String? = nil, onDiscoveryStatus: (@Sendable (MacLinkDiscoveryStatus) -> Void)? = nil) throws {
        self.host = host
        key = try MacLinkWire.key(secret)
        serviceName = MacLinkWire.serviceName(secret)
        self.onDiscoveryStatus = onDiscoveryStatus
    }

    public static func enroll(code: String, host: String? = nil) async throws -> String {
        guard code.utf8.count == 6, code.utf8.allSatisfy({ (48...57).contains($0) }) else {
            throw MacLinkError.invalidSecret
        }
        let endpoint: NWEndpoint
        let publicKey: Data
        if let host {
            endpoint = .hostPort(host: NWEndpoint.Host(host), port: MacLinkWire.tunnelPort)
            publicKey = try await withTimeout(.seconds(4)) { try await exchange(endpoint: endpoint, request: MacLinkWire.setupRequest) }
        } else {
            endpoint = try await withTimeout(.seconds(4)) { try await discover(setup: true) }
            guard case let .service(name, _, _, _) = endpoint,
                  let key = Data(base64Encoded: String(name.dropFirst(MacLinkWire.setup.count))) else {
                throw MacLinkError.unavailable
            }
            publicKey = key
        }
        let local = Curve25519.KeyAgreement.PrivateKey()
        let ephemeral = try MacLinkWire.enrollmentKey(local, remote: publicKey, code: code)
        let challenge = UUID()
        let request = MacLinkWire.Enrollment(publicKey: local.publicKey.rawRepresentation,
                                             challenge: try MacLinkWire.seal(challenge, key: ephemeral))
        let bytes = try JSONEncoder().encode(request)
        let reply = try await withTimeout(.seconds(4)) { try await exchange(endpoint: endpoint, request: bytes) }
        let result = try MacLinkWire.open(reply, as: MacLinkWire.Credentials.self, key: ephemeral)
        guard result.challenge == challenge else { throw MacLinkError.invalidMessage }
        let client = try MacLinkClient(secret: result.secret)
        let confirmation = MacLinkWire.Request(recording: nil, audio: Data(), challenge: challenge)
        let sealed = try MacLinkWire.seal(confirmation, key: client.key)
        let ack = try await withTimeout(.seconds(4)) { try await exchange(endpoint: endpoint, request: sealed) }
        guard try MacLinkWire.open(ack, as: UUID.self, key: client.key) == challenge else {
            throw MacLinkError.invalidMessage
        }
        return result.secret
    }

    func workerStatus(pendant: MacPendantStatus? = nil, quick: Bool = false) async throws -> MacWorkerStatus {
        let challenge = UUID()
        let request = MacLinkWire.Request(recording: nil, audio: Data(), challenge: challenge, status: true, pendant: pendant)
        let reply = try await send(request, timeout: quick ? .seconds(1) : .seconds(3), attempts: quick ? 1 : 3)
        let status = try MacLinkWire.open(reply, as: MacWorkerStatus.self, key: key)
        guard status.challenge == challenge else { throw MacLinkError.invalidMessage }
        return status
    }

    public func pair(disconnect: Bool = false) async throws {
        let challenge = UUID()
        let request = MacLinkWire.Request(recording: nil, audio: Data(), challenge: challenge, disconnect: disconnect)
        let reply = try await send(request, timeout: .seconds(4))
        guard try MacLinkWire.open(reply, as: UUID.self, key: key) == challenge else { throw MacLinkError.invalidMessage }
    }

    func execute(_ command: MacCommand) async throws -> MacCommand.Result {
        let request = MacLinkWire.Request(recording: nil, audio: Data(), command: command)
        let reply: Data
        do {
            reply = try await send(request, timeout: .seconds(15), attempts: 1)
        } catch {
            let lookup = MacLinkWire.Request(recording: nil, audio: Data(), commandStatus: command.id)
            reply = try await send(lookup, timeout: .seconds(3), attempts: 1)
        }
        let outcome = try MacLinkWire.open(reply, as: MacCommand.Result.self, key: key)
        guard outcome.id == command.id else { throw MacLinkError.invalidMessage }
        return outcome
    }

    public func transcribe(_ recording: Recording, audio: URL, urgent: Bool = false) async throws -> Transcript {
        let values = try audio.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0, size <= MacLinkWire.maxAudio else { throw MacLinkError.invalidAudio }
        let bytes = try Data(contentsOf: audio, options: [.mappedIfSafe])
        guard bytes.count <= MacLinkWire.maxAudio else { throw MacLinkError.invalidAudio }
        let reply = try await send(MacLinkWire.Request(recording: recording, audio: bytes, urgent: urgent ? true : nil),
                                   timeout: urgent ? .seconds(8) : MacLinkWire.exchangeTimeout, attempts: urgent ? 1 : 3)
        let result = try MacLinkWire.open(reply, as: Transcript.self, key: key)
        do { try result.validate(for: recording) } catch { throw MacLinkError.invalidTranscript }
        return result
    }

    private func send(_ message: MacLinkWire.Request, timeout: Duration, attempts: Int = 3) async throws -> Data {
        let request = try MacLinkWire.seal(message, key: key)
        var lastError: Error = MacLinkError.unavailable
        for _ in 0..<attempts {
            var contacted = false
            do {
                let endpoint: NWEndpoint
                if let host {
                    endpoint = .hostPort(host: NWEndpoint.Host(host), port: MacLinkWire.tunnelPort)
                } else {
                    endpoint = try await Self.withTimeout(min(timeout, MacLinkWire.discoveryTimeout)) { [self] in
                        try await Self.discover(serviceName: serviceName, onDiscoveryStatus: onDiscoveryStatus)
                    }
                }
                contacted = true
                return try await Self.withTimeout(timeout) { try await Self.exchange(endpoint: endpoint, request: request) }
            } catch {
                lastError = error
                if Task.isCancelled { throw CancellationError() }
                if case MacLinkError.timedOut = error, contacted { break }
            }
        }
        onDiscoveryStatus?(.unavailable)
        throw lastError
    }

    private static func withTimeout<T: Sendable>(_ duration: Duration,
                                         operation: @escaping @Sendable () async throws -> T) async throws -> T {
        try await withThrowingTaskGroup(of: T.self) { group in
            group.addTask { try await operation() }
            group.addTask {
                try await Task.sleep(for: duration)
                throw MacLinkError.timedOut
            }
            let result = try await group.next()!
            group.cancelAll()
            return result
        }
    }

    private static func discover(serviceName: String = "", setup: Bool = false,
                                 onDiscoveryStatus: (@Sendable (MacLinkDiscoveryStatus) -> Void)? = nil) async throws -> NWEndpoint {
        onDiscoveryStatus?(.searching)
        let browser = NWBrowser(for: .bonjour(type: MacLinkWire.service, domain: nil), using: MacLinkWire.parameters(nearby: true))
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let once = MacLinkOnce()
                browser.browseResultsChangedHandler = { results, _ in
                    if let endpoint = results.first(where: {
                        if case let .service(name, _, _, _) = $0.endpoint {
                            if setup { return name.hasPrefix(MacLinkWire.setup) }
                            return name == serviceName || name == MacLinkWire.setup + serviceName
                        }
                        return false
                    })?.endpoint {
                        onDiscoveryStatus?(.found)
                        once.run { continuation.resume(returning: endpoint) }
                        browser.cancel()
                    }
                }
                browser.stateUpdateHandler = { state in
                    if case .failed = state {
                        onDiscoveryStatus?(.unavailable)
                        browser.cancel()
                        once.run { continuation.resume(throwing: MacLinkError.unavailable) }
                    } else if case .cancelled = state {
                        once.run { continuation.resume(throwing: CancellationError()) }
                    }
                }
                browser.start(queue: DispatchQueue(label: "com.omi.bench.mac-link-discovery"))
            }
        } onCancel: { browser.cancel() }
    }

    private static func exchange(endpoint: NWEndpoint, request: Data) async throws -> Data {
        let nearby: Bool
        if case .service = endpoint { nearby = true } else { nearby = false }
        let connection = NWConnection(to: endpoint, using: MacLinkWire.parameters(nearby: nearby))
        let link = MacLinkConnection(connection)
        return try await withTaskCancellationHandler {
            defer { connection.cancel() }
            try await withCheckedThrowingContinuation { continuation in
            let once = MacLinkOnce()
            connection.stateUpdateHandler = { state in
                switch state {
                case .ready: once.run { continuation.resume() }
                case .failed(let error): once.run { continuation.resume(throwing: error) }
                case .cancelled: once.run { continuation.resume(throwing: MacLinkError.disconnected) }
                default: break
                }
            }
            connection.start(queue: DispatchQueue(label: "com.omi.bench.mac-link-connection"))
            }
            let framed = try MacLinkWire.frame(request)
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                connection.send(content: framed, completion: .contentProcessed { error in
                    if let error { continuation.resume(throwing: error) } else { continuation.resume() }
                })
            }
            return try await link.receiveFrame()
        } onCancel: { connection.cancel() }
    }
}
