import Foundation
import Testing
@testable import BenchCore

private actor PendantStatusBox {
    private var value: MacPendantStatus?

    func set(_ value: MacPendantStatus) {
        self.value = value
    }

    func get() -> MacPendantStatus? {
        value
    }
}

struct MacLinkTests {
    @Test func rejectsShortPairingSecrets() {
        #expect(throws: MacLinkError.invalidSecret) {
            _ = try MacLinkClient(secret: "too-short")
        }
    }

    @Test func encryptsAndAuthenticatesPayloads() throws {
        let key = try MacLinkWire.key("0123456789abcdef")
        let recording = Recording(id: UUID(), created: Date(), source: "test", duration: 1)
        let transcript = Transcript(recording: recording, engine: "test", version: "1", elapsed: 0.1,
                                    segments: [Segment(start: 0, end: 1, speaker: nil, text: "hello")])
        let encoded = try MacLinkWire.seal(transcript, key: key)
        let decoded = try MacLinkWire.open(encoded, as: Transcript.self, key: key)
        #expect(decoded == transcript)
    }

    @Test(.timeLimit(.minutes(1)))
    func loopbackServerClientTransfer() async throws {
        let secret = "0123456789abcdef-loopback"
        let recording = Recording(id: UUID(), created: Date(), source: "test", duration: 1)
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("mac-link-test-\(UUID()).wav")
        let bytes = Data(repeating: 7, count: 4096)
        try bytes.write(to: audio)
        defer { try? FileManager.default.removeItem(at: audio) }
        let expectedPendant = MacPendantStatus(charge: 42, charging: false, connected: true,
                                                freePercent: 67, pending: 123, releaseEnabled: true)
        let pendantStatus = PendantStatusBox()
        let server = try MacLinkServer(secret: secret, pairingChanged: { paired in
            #expect(paired)
        }, status: { challenge in
            MacWorkerStatus(activity: "Transcribing from iCloud", pending: 5, processed: 20, challenge: challenge)
        }, pendantChanged: { value in
            await pendantStatus.set(value)
        }, execute: { command in
            #expect(command.operation == .openApp("Calendar"))
            return .init(id: command.id, status: .completed, detail: "Calendar opened")
        }, recognize: { _, clip in
            Transcript(recording: clip, engine: "urgent", version: "1", elapsed: 0.01,
                       segments: [Segment(start: 0, end: 1, speaker: nil, text: "open calendar")])
        }) { url, clip in
            #expect(clip == recording)
            let received = try Data(contentsOf: url)
            #expect(received == bytes)
            return Transcript(recording: clip, engine: "loopback", version: "1", elapsed: 0.01,
                              segments: [Segment(start: 0, end: 1, speaker: nil, text: "ok")])
        }
        try server.start(paired: true)
        defer { server.stop() }
        let client = try MacLinkClient(secret: secret)
        try await client.pair()
        let status = try await client.workerStatus(pendant: expectedPendant)
        #expect(status.pending == 5)
        #expect(status.processed == 20)
        #expect(await pendantStatus.get() == expectedPendant)
        let result = try await client.transcribe(recording, audio: audio)
        #expect(result.engine == "loopback")
        let command = MacCommand(id: UUID(), given: Date(), operation: .openApp("Calendar"))
        let receipt = try await client.execute(command)
        #expect(receipt.status == .completed)
        #expect(receipt.id == command.id)
        let urgent = try await client.transcribe(recording, audio: audio, urgent: true)
        #expect(urgent.engine == "urgent")
    }

    @Test(.timeLimit(.minutes(1)))
    func discoveryTimeoutIsBounded() async throws {
        let client = try MacLinkClient(secret: "0123456789abcdef-no-server")
        let recording = Recording(id: UUID(), created: Date(), source: "test", duration: 1)
        let audio = FileManager.default.temporaryDirectory.appendingPathComponent("mac-link-timeout-\(UUID()).wav")
        try Data([1]).write(to: audio)
        defer { try? FileManager.default.removeItem(at: audio) }
        do {
            _ = try await client.transcribe(recording, audio: audio)
            Issue.record("expected discovery to fail")
        } catch let error as MacLinkError {
            #expect(error == .unavailable || error == .timedOut)
        }
    }
}
