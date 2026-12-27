#if DEBUG
import AVFoundation

// Runs on three synthetic files only. Never open the user's voice vault.
func voiceTrial() async {
    let log = URL.documentsDirectory.appendingPathComponent("voice-check.txt")
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    func report(_ state: String) {
        try? state.write(to: log, atomically: true, encoding: .utf8)
    }
    func sample(_ name: String) async throws -> [Float] {
        report("Testing synthetic " + name)
        let audio = URL.documentsDirectory.appendingPathComponent("voice-trial-\(name).wav")
        let file = try AVAudioFile(forReading: audio)
        let duration = Double(file.length) / file.processingFormat.sampleRate
        let segment = Segment(start: 0, end: duration, speaker: "Trial", text: "Synthetic")
        return try await VoiceEmbedding.extract(audio: audio, segments: [segment])
    }
    do {
        let vault = VoiceVault(root: root)
        let enrollment = try await sample("enroll")
        try await vault.enroll(name: "Synthetic", embedding: enrollment, run: UUID(), speaker: "A")
        let match = try await vault.suggestion(sample("repeat"))
        let other = try await vault.suggestion(sample("other"))
        guard let id = try await vault.profiles().first?.id else { throw StoreError.invalidResult }
        try await vault.forget(id)
        let empty = try await vault.profiles().isEmpty
        report("Same voice suggested \(match != nil), different voice rejected \(other == nil), forgotten \(empty)")
    } catch { report("Synthetic voice test failed. " + error.localizedDescription) }
}
#endif
