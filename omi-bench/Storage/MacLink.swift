import CryptoKit
import Foundation
import Network

/// The state of the Bonjour search used by `MacLinkClient`.
public enum MacLinkDiscoveryStatus: Sendable, Equatable {
    case searching
    case found
    case unavailable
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
    static let service = "_omibench._tcp"
    static let phone = "Omi Bench iPhone"
    static let setup = "Omi Bench setup "
    static let maxAudio = 128 * 1024 * 1024
    // JSON base64 expands the audio by roughly one third, plus metadata and GCM overhead.
    static let maxMessage = maxAudio + maxAudio / 2 + 4 * 1024 * 1024
    static let discoveryTimeout: Duration = .seconds(2)
    static let exchangeTimeout: Duration = .seconds(60)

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
    private let key: SymmetricKey
    private let serviceName: String
    private let transcribe: @Sendable (URL, Recording) async throws -> Transcript
    private let pairingChanged: @Sendable (Bool) async -> Void
    private let queue = DispatchQueue(label: "com.omi.bench.mac-link")
    private var listener: NWListener?
    private var temporaryFiles = Set<URL>()
    private let temporaryFilesLock = NSLock()

    public init(secret: String, pairingChanged: @escaping @Sendable (Bool) async -> Void = { _ in },
                transcribe: @escaping @Sendable (URL, Recording) async throws -> Transcript) throws {
        key = try MacLinkWire.key(secret)
        serviceName = MacLinkWire.serviceName(secret)
        self.transcribe = transcribe
        self.pairingChanged = pairingChanged
    }

    public func start(paired: Bool = false) throws {
        guard listener == nil else { return }
        let listener = try NWListener(using: .tcp, on: .any)
        listener.service = service(paired: paired)
        listener.stateUpdateHandler = { [weak self] state in
            if case .failed = state { self?.stop() }
        }
        listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
        self.listener = listener
        listener.start(queue: queue)
    }

    private func service(paired: Bool) -> NWListener.Service {
        NWListener.Service(name: paired ? serviceName : MacLinkWire.setup + serviceName, type: MacLinkWire.service)
    }

    func advertise(paired: Bool) {
        queue.async { self.listener?.service = self.service(paired: paired) }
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
                let request = try MacLinkWire.open(try await link.receiveFrame(), as: MacLinkWire.Request.self, key: key)
                if let challenge = request.challenge, request.recording == nil, request.audio.isEmpty {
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
                let transcript = try await transcribe(url, recording)
                try transcript.validate(for: recording)
                try await reply(transcript, on: connection)
            } catch { connection.cancel() }
        }
    }

    private func reply<T: Encodable>(_ value: T, on connection: NWConnection) async throws {
        let payload = try MacLinkWire.frame(MacLinkWire.seal(value, key: key))
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            connection.send(content: payload, completion: .contentProcessed { error in
                if let error { continuation.resume(throwing: error) } else { continuation.resume() }
            })
        }
    }
}

public final class MacLinkClient: @unchecked Sendable {
    private let key: SymmetricKey
    private let serviceName: String
    public var onDiscoveryStatus: (@Sendable (MacLinkDiscoveryStatus) -> Void)?

    public init(secret: String, onDiscoveryStatus: (@Sendable (MacLinkDiscoveryStatus) -> Void)? = nil) throws {
        key = try MacLinkWire.key(secret)
        serviceName = MacLinkWire.serviceName(secret)
        self.onDiscoveryStatus = onDiscoveryStatus
    }

    public func pair(disconnect: Bool = false) async throws {
        let challenge = UUID()
        let request = MacLinkWire.Request(recording: nil, audio: Data(), challenge: challenge, disconnect: disconnect)
        let reply = try await send(request, timeout: .seconds(4))
        guard try MacLinkWire.open(reply, as: UUID.self, key: key) == challenge else { throw MacLinkError.invalidMessage }
    }

    public func transcribe(_ recording: Recording, audio: URL) async throws -> Transcript {
        let values = try audio.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0, size <= MacLinkWire.maxAudio else { throw MacLinkError.invalidAudio }
        let bytes = try Data(contentsOf: audio, options: [.mappedIfSafe])
        guard bytes.count <= MacLinkWire.maxAudio else { throw MacLinkError.invalidAudio }
        let reply = try await send(MacLinkWire.Request(recording: recording, audio: bytes), timeout: MacLinkWire.exchangeTimeout)
        let result = try MacLinkWire.open(reply, as: Transcript.self, key: key)
        do { try result.validate(for: recording) } catch { throw MacLinkError.invalidTranscript }
        return result
    }

    private func send(_ message: MacLinkWire.Request, timeout: Duration) async throws -> Data {
        let request = try MacLinkWire.seal(message, key: key)
        var lastError: Error = MacLinkError.unavailable
        for _ in 0..<3 {
            var contacted = false
            do {
                let endpoint = try await withTimeout(MacLinkWire.discoveryTimeout) { [self] in try await self.discover() }
                contacted = true
                return try await withTimeout(timeout) { [self] in try await self.exchange(endpoint: endpoint, request: request) }
            } catch {
                lastError = error
                if Task.isCancelled { throw CancellationError() }
                if case MacLinkError.timedOut = error, contacted { break }
            }
        }
        onDiscoveryStatus?(.unavailable)
        throw lastError
    }

    private func withTimeout<T: Sendable>(_ duration: Duration,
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

    private func discover() async throws -> NWEndpoint {
        onDiscoveryStatus?(.searching)
        let browser = NWBrowser(for: .bonjour(type: MacLinkWire.service, domain: nil), using: .tcp)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let once = MacLinkOnce()
                browser.browseResultsChangedHandler = { results, _ in
                    if let endpoint = results.first(where: {
                        if case let .service(name, _, _, _) = $0.endpoint {
                            return name == self.serviceName || name == MacLinkWire.setup + self.serviceName
                        }
                        return false
                    })?.endpoint {
                        self.onDiscoveryStatus?(.found)
                        browser.cancel()
                        once.run { continuation.resume(returning: endpoint) }
                    }
                }
                browser.stateUpdateHandler = { state in
                    if case .failed = state {
                        self.onDiscoveryStatus?(.unavailable)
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

    private func exchange(endpoint: NWEndpoint, request: Data) async throws -> Data {
        let connection = NWConnection(to: endpoint, using: .tcp)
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
