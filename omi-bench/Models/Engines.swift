import AVFoundation
import FluidAudio
#if os(iOS)
import Speech
#endif

protocol LocalEngine: Sendable {
    var name: String { get }
    var version: String { get }
    func status() async -> String
    func install() async throws
    func run(_ url: URL) async throws -> [Segment]
}

enum ModelError: LocalizedError {
    case unavailable, incomplete, noSpeech, tooShort

    var errorDescription: String? {
        switch self {
        case .unavailable: return "This model or language is unavailable on this device."
        case .incomplete: return "The recognizer returned incomplete text or invalid timestamps."
        case .noSpeech: return "No speech was recognized."
        case .tooShort: return "Audio is shorter than Parakeet’s 300 ms minimum."
        }
    }
}

enum SpeakerModel {
    static let cache = Cache()
    static let revision = Repo.diarizer.revision
    static let version = "Community-1 \(revision.prefix(7)) · FluidAudio 0.18.8"
    static let folder = OfflineDiarizerModels.defaultModelsDirectory()
        .appendingPathComponent(Repo.diarizer.folderName)

    // Share only the read-only models. Each job owns its manager and speaker settings.
    actor Cache {
        private var foreground = false
        private var models: OfflineDiarizerModels?
        private var expiration: Task<Void, Never>?
        private var generation = 0

        func setForeground(_ active: Bool) {
            foreground = active
            if !active { clear() }
        }

        func clear() {
            generation += 1
            expiration?.cancel()
            expiration = nil
            models = nil
        }

        private var canRetain: Bool {
            let thermal = ProcessInfo.processInfo.thermalState
            return foreground && (thermal == .nominal || thermal == .fair)
        }

        func load() async throws -> OfflineDiarizerModels {
            try Task.checkCancellation()
            if !canRetain { clear() }
            let current = generation
            let loaded: OfflineDiarizerModels
            if let models {
                loaded = models
            } else {
                loaded = try await OfflineDiarizerModels.load()
                try Task.checkCancellation()
            }
            // A warning or background transition during loading invalidates the insert.
            guard current == generation, canRetain else { return loaded }
            models = loaded
            expiration?.cancel()
            expiration = Task {
                do { try await Task.sleep(for: .seconds(30)) }
                catch { return }
                clear()
            }
            return loaded
        }
    }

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
        await cache.clear()
        try Task.checkCancellation()
        _ = try await OfflineDiarizerModels.load()
        try Task.checkCancellation()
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
        manager.initialize(models: try await cache.load())
        try Task.checkCancellation()
        let speakers: [TimedSpeakerSegment]
        do {
            speakers = try await manager.process(url).segments
        } catch {
            // A diarization failure must not discard recognized words.
            try Task.checkCancellation()
            speakers = []
        }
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
        try await run(url, progress: nil)
    }

    func run(_ url: URL, progress: (@Sendable (Int) -> Void)?) async throws -> [Segment] {
        ModelHub.offlineMode = true
        guard await status() == "Installed" else { throw ModelError.unavailable }
        let parts = try await recognize(url, progress: progress)
        return try await SpeakerModel.label(parts, from: url, count: count)
    }

    // A command needs word timing, without loading the speaker model or
    // waiting for a conversation analysis.
    func commandWords(_ url: URL) async throws -> [Segment] {
        guard await status() != "Download required" else { throw ModelError.unavailable }
        let words = try await recognize(url, progress: nil)
        return words.map { Segment(start: $0.start, end: $0.end, speaker: nil,
                                   text: $0.text.trimmingCharacters(in: .whitespaces), confidence: $0.confidence) }
    }

    private func recognize(_ url: URL, progress: (@Sendable (Int) -> Void)?) async throws -> [SpeechPart] {
        try Task.checkCancellation()
        let file = try AVAudioFile(forReading: url)
        let duration = Double(file.length) / file.fileFormat.sampleRate
        file.close()
        guard duration >= ASRConstants.minimumAudioDurationSeconds else { throw ModelError.tooShort }
        let models = try AsrModels.loadLocal(from: folder, version: .v3, encoderPrecision: .int8V2)
        try Task.checkCancellation()
        let manager = AsrManager(models: models)
        var state = try TdtDecoderState(decoderLayers: models.version.decoderLayers)
        let observer: Task<Void, Never>?
        if let progress {
            let stream = await manager.transcriptionProgressStream
            observer = Task {
                do {
                    for try await value in stream where value.isFinite && value < 1 {
                        progress(Int((max(0, value) * 100).rounded(.down)))
                    }
                } catch { return }
            }
        } else {
            observer = nil
        }
        defer { observer?.cancel() }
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

#if os(iOS)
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

#endif

struct SpeechPart {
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
    var turns: [(speaker: String?, part: SpeechPart, units: [TimedText])] = []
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
        let unit = TimedText(start: part.start, end: min(part.end, duration), text: part.text)
        if let last = turns.last, last.speaker == speaker, part.start - last.part.end < 1,
           part.end - last.part.start < 20 {
            turns[turns.count - 1].part.append(part)
            turns[turns.count - 1].units.append(unit)
        } else {
            turns.append((speaker, part, [unit]))
        }
    }
    return turns.compactMap { turn in
        let text = turn.part.text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var segment = Segment(start: turn.part.start, end: min(turn.part.end, duration), speaker: turn.speaker,
                              text: text, confidence: turn.part.confidence)
        segment.units = turn.units
        return segment
    }
}
