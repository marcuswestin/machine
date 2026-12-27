import AVFoundation
import FluidAudio
import Speech

private enum ModelError: LocalizedError {
    case unavailable, incomplete, noSpeech

    var errorDescription: String? {
        switch self {
        case .unavailable: return "This model or language is unavailable on this device."
        case .incomplete: return "The recognizer returned incomplete text or invalid timestamps."
        case .noSpeech: return "No speech was recognized."
        }
    }
}

private enum SpeakerModel {
    static let revision = Repo.diarizer.revision
    static let version = "Community-1 \(revision.prefix(7)) · FluidAudio 0.18.8"
    static let folder = OfflineDiarizerModels.defaultModelsDirectory()
        .appendingPathComponent(Repo.diarizer.folderName)

    static func installed(_ folder: URL, revision: String) -> Bool {
        let marker = folder.appendingPathComponent(".fluidaudio-revision")
        return (try? String(contentsOf: marker, encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)) == revision
    }

    static var ready: Bool {
        installed(folder, revision: revision) && ModelNames.OfflineDiarizer.requiredModels.allSatisfy {
            FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path)
        }
    }

    static func install() async throws {
        try Task.checkCancellation()
        _ = try await OfflineDiarizerModels.load()
    }

    static func label(_ parts: [SpeechPart], from url: URL, count: Int?) async throws -> [Segment] {
        try Task.checkCancellation()
        guard !parts.isEmpty else { throw ModelError.noSpeech }
        let file = try AVAudioFile(forReading: url)
        let duration = Double(file.length) / file.fileFormat.sampleRate
        // More overlapping windows for brief turns. Keep the segmentation batch
        // small so processing a long clip leaves memory for the Bluetooth spool.
        var config = OfflineDiarizerConfig.default
        config.segmentation.stepRatio = 0.1
        config.segmentation.batchSize = 8
        config.embedding.batchSize = 8
        config.clustering.numSpeakers = count
        let manager = OfflineDiarizerManager(config: config)
        manager.initialize(models: try await OfflineDiarizerModels.load())
        let speakers = try await manager.process(url).segments
        return try align(parts, to: speakers, duration: duration)
    }
}

struct ParakeetEngine: LocalEngine {
    let name = "Parakeet v3"
    private static let revision = "7dd20fe6b1797d35f5e3307e8b1732d9a178edfe"
    var count: Int? = nil
    var version: String {
        "TDT 0.6B int8-v2 \(Self.revision.prefix(7)) · \(SpeakerModel.version) · 1s hop · voices \(count.map(String.init) ?? "auto")"
    }

    private var folder: URL { AsrModels.defaultCacheDirectory(for: .v3) }

    func status() async -> String {
        guard SpeakerModel.installed(folder, revision: Self.revision),
              AsrModels.modelsExist(at: folder, version: .v3, encoderPrecision: .int8V2)
        else { return "Download required" }
        return SpeakerModel.ready ? "Installed" : "Speaker model required"
    }

    func install() async throws {
        ModelRegistry.revisionOverrides = [Repo.parakeetV3.remotePath: Self.revision]
        ModelHub.offlineMode = false
        defer { ModelHub.offlineMode = true }
        _ = try await AsrModels.download(version: .v3, encoderPrecision: .int8V2)
        if !SpeakerModel.ready { try await SpeakerModel.install() }
    }

    func run(_ url: URL) async throws -> [Segment] {
        ModelHub.offlineMode = true
        guard await status() == "Installed" else { throw ModelError.unavailable }
        let parts = try await recognize(url)
        return try await SpeakerModel.label(parts, from: url, count: count)
    }

    private func recognize(_ url: URL) async throws -> [SpeechPart] {
        let models = try AsrModels.loadLocal(from: folder, version: .v3, encoderPrecision: .int8V2)
        let manager = AsrManager(models: models)
        var state = try TdtDecoderState(decoderLayers: models.version.decoderLayers)
        try Task.checkCancellation()
        let result = try await manager.transcribe(url, decoderState: &state)
        await manager.cleanup()
        guard !result.text.isEmpty else { throw ModelError.noSpeech }
        guard let tokens = result.tokenTimings,
              tokens.map(\.token).joined().trimmingCharacters(in: .whitespaces) == result.text else {
            throw ModelError.incomplete
        }
        // FluidAudio normalizes SentencePiece word boundaries to leading spaces.
        var words: [SpeechPart] = []
        for token in tokens where !token.token.isEmpty {
            let part = SpeechPart(start: token.startTime, end: token.endTime,
                                  text: token.token, confidence: Double(token.confidence))
            if !words.isEmpty && !token.token.hasPrefix(" ") {
                words[words.count - 1].append(part)
            } else {
                words.append(part)
            }
        }
        return words
    }
}

struct AppleEngine: LocalEngine {
    let locale: String
    var count: Int? = nil
    let name = "Apple SpeechAnalyzer"
    var version: String {
        // Apple exposes the OS build and locale, but no speech asset revision.
        "\(locale) · iOS \(ProcessInfo.processInfo.operatingSystemVersionString) · \(SpeakerModel.version) · 1s hop · voices \(count.map(String.init) ?? "auto")"
    }

    private func transcriber() async throws -> SpeechTranscriber {
        guard SpeechTranscriber.isAvailable,
              let supported = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: locale))
        else { throw ModelError.unavailable }
        return SpeechTranscriber(locale: supported, transcriptionOptions: [], reportingOptions: [],
                                 attributeOptions: [.audioTimeRange, .transcriptionConfidence])
    }

    func status() async -> String {
        guard let speech = try? await transcriber() else { return "Unavailable for this language or device" }
        switch await AssetInventory.status(forModules: [speech]) {
        case .installed: return SpeakerModel.ready ? "Installed" : "Speaker model required"
        case .downloading: return "Downloading"
        case .supported: return "Download required"
        default: return "Unavailable for this language or device"
        }
    }

    func install() async throws {
        ModelHub.offlineMode = false
        defer { ModelHub.offlineMode = true }
        let speech = try await transcriber()
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [speech]) {
            try await request.downloadAndInstall()
        }
        if !SpeakerModel.ready { try await SpeakerModel.install() }
    }

    func run(_ url: URL) async throws -> [Segment] {
        ModelHub.offlineMode = true
        let parts = try await recognize(url)
        return try await SpeakerModel.label(parts, from: url, count: count)
    }

    private func recognize(_ url: URL) async throws -> [SpeechPart] {
        let speech = try await transcriber()
        guard await AssetInventory.status(forModules: [speech]) == .installed, SpeakerModel.ready
        else { throw ModelError.unavailable }
        let analyzer = SpeechAnalyzer(modules: [speech], options: .init(priority: .utility, modelRetention: .whileInUse))
        let file = try AVAudioFile(forReading: url)
        return try await withTaskCancellationHandler {
            async let parts = collect(speech)
            do {
                guard let end = try await analyzer.analyzeSequence(from: file) else { throw ModelError.noSpeech }
                try await analyzer.finalizeAndFinish(through: end)
                return try await parts
            } catch {
                await analyzer.cancelAndFinishNow()
                throw error
            }
        } onCancel: {
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    private func collect(_ speech: SpeechTranscriber) async throws -> [SpeechPart] {
        var parts: [SpeechPart] = []
        for try await result in speech.results where result.isFinal {
            try Task.checkCancellation()
            for run in result.text.runs {
                let range = run.audioTimeRange ?? result.range
                parts.append(SpeechPart(start: range.start.seconds, end: range.end.seconds,
                                        text: String(result.text[run.range].characters),
                                        confidence: run.transcriptionConfidence))
            }
        }
        return parts
    }
}

private struct SpeechPart {
    let start: Double
    var end: Double
    var text: String
    var confidence: Double?
    private var count = 1

    init(start: Double, end: Double, text: String, confidence: Double?) {
        self.start = start
        self.end = end
        self.text = text
        self.confidence = confidence
    }

    mutating func append(_ next: SpeechPart) {
        end = max(end, next.end)
        text += next.text
        if let current = confidence, let new = next.confidence {
            confidence = (current * Double(count) + new) / Double(count + 1)
        } else {
            confidence = nil
        }
        count += 1
    }
}

// Choose the speaker with the most overlap per word, leaving unvoiced gaps unlabeled.
private func align(_ parts: [SpeechPart], to speakers: [TimedSpeakerSegment], duration: Double) throws -> [Segment] {
    let sorted = speakers.sorted { $0.startTimeSeconds < $1.startTimeSeconds }
    var first = 0
    var turns: [(speaker: String?, part: SpeechPart)] = []
    var previous = 0.0
    for part in parts {
        try Task.checkCancellation()
        guard part.start >= previous, part.start < duration, part.end > part.start,
              part.end <= duration + 0.5 else { throw ModelError.incomplete }
        previous = part.start
        while first < sorted.count && Double(sorted[first].endTimeSeconds) <= part.start { first += 1 }
        var speaker: String?
        var best = 0.0
        for candidate in sorted[first...] {
            let start = Double(candidate.startTimeSeconds)
            if start >= part.end { break }
            let overlap = min(part.end, Double(candidate.endTimeSeconds)) - max(part.start, start)
            if overlap > best {
                best = overlap
                speaker = candidate.speakerId
            }
        }
        if let last = turns.last, last.speaker == speaker, part.start - last.part.end < 1,
           part.end - last.part.start < 20 {
            turns[turns.count - 1].part.append(part)
        } else {
            turns.append((speaker, part))
        }
    }
    return turns.compactMap { turn in
        let text = turn.part.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        return Segment(start: turn.part.start, end: min(turn.part.end, duration), speaker: turn.speaker,
                       text: text, confidence: turn.part.confidence)
    }
}
