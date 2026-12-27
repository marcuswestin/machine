import Foundation
import FluidAudio

enum VoiceEmbedding {
    private enum Issue: LocalizedError {
        case invalidSelection, insufficientSpeech, poorAudio, multipleVoices, invalidVector

        var errorDescription: String? {
            switch self {
            case .invalidSelection: return "Select valid portions of a single voice."
            case .insufficientSpeech: return "Use at least 10 seconds of clear speech from one person."
            case .poorAudio: return "The sample is too quiet or clipped. Try a clearer recording."
            case .multipleVoices: return "Multiple voices were detected. Choose a quieter, solo sample."
            case .invalidVector: return "The speaker model could not extract a usable voice profile."
            }
        }
    }

    static func extract(audio: URL, segments: [Segment]) async throws -> [Float] {
        try Task.checkCancellation()
        let rate = 16_000
        let source = try AudioSourceFactory().makeDiskBackedSource(from: audio, targetSampleRate: rate).source
        defer { source.cleanup() }
        let samples = try selectedSamples(segments, source: source, rate: rate)

        // Use the installed Community-1 models. Never trigger the SDK's download
        // and recovery path during enrollment or matching.
        ModelHub.offlineMode = true
        var config = OfflineDiarizerConfig.default
        config.segmentation.batchSize = 8
        config.embedding.batchSize = 8
        let manager = OfflineDiarizerManager(config: config)
        manager.initialize(models: try await OfflineDiarizerModels.load())
        try Task.checkCancellation()
        let result = try await manager.process(audio: samples)
        try Task.checkCancellation()
        guard let database = result.speakerDatabase, !database.isEmpty else { throw Issue.insufficientSpeech }
        guard database.count == 1 else { throw Issue.multipleVoices }
        let speech = result.segments.reduce(0.0) { $0 + Double($1.durationSeconds) }
        guard speech >= 10, speech >= Double(samples.count) / Double(rate) * 0.5 else {
            throw Issue.insufficientSpeech
        }
        guard let vector = database.values.first, vector.count == 256,
              SpeakerUtilities.validateEmbedding(vector) else { throw Issue.invalidVector }
        let length = vector.reduce(Float.zero) { $0 + $1 * $1 }.squareRoot()
        guard length.isFinite, length > 0 else { throw Issue.invalidVector }
        return vector.map { $0 / length }
    }

    private static func selectedSamples(_ segments: [Segment], source: DiskBackedAudioSampleSource,
                                        rate: Int) throws -> [Float] {
        guard let first = segments.first, segments.allSatisfy({ $0.speaker == first.speaker }) else {
            throw Issue.invalidSelection
        }
        let duration = Double(source.sampleCount) / Double(rate)
        let limit = 90 * rate
        var samples: [Float] = []
        var previousEnd = 0
        for segment in segments {
            try Task.checkCancellation()
            guard segment.start >= 0, segment.end > segment.start, segment.end <= duration else {
                throw Issue.invalidSelection
            }
            // Adjacent words can overlap. Count each source sample once.
            let start = max(previousEnd, Int((segment.start * Double(rate)).rounded()))
            let end = Int((segment.end * Double(rate)).rounded())
            let count = min(limit - samples.count, end - start)
            guard count > 0 else { continue }
            var buffer = [Float](repeating: 0, count: count)
            try buffer.withUnsafeMutableBufferPointer {
                try source.copySamples(into: $0.baseAddress!, offset: start, count: count)
            }
            samples.append(contentsOf: buffer)
            previousEnd = end
        }
        guard samples.count >= 10 * rate else { throw Issue.insufficientSpeech }
        let meanSquare = samples.reduce(Float.zero) { $0 + $1 * $1 } / Float(samples.count)
        let clipped = samples.reduce(0) { $0 + (abs($1) >= 0.999 ? 1 : 0) }
        guard meanSquare.isFinite, meanSquare > 0.00001, clipped < samples.count / 100 else {
            throw Issue.poorAudio
        }
        return samples
    }
}
