import FluidAudio
import Foundation

actor JointSpeakers {
    static var installed: Bool { SpeakerModel.ready }

    private nonisolated func windows(_ store: RecordingStore) -> SpeakerWindows {
        SpeakerWindows(store: store, version: "joint-1 · \(SpeakerModel.version) · 1s hop")
    }

    nonisolated func cached(_ spans: [TimelineSpan], store: RecordingStore) throws -> SpeakerEvidence {
        try windows(store).active().cached(spans)
    }

    func refine(_ spans: [TimelineSpan], items: [Conversation], store: RecordingStore,
                force: Bool = true, rebuild: Bool = false,
                progress: @escaping @Sendable (Set<UUID>, Int) -> Void = { _, _ in },
                shouldYield: @Sendable () async -> Bool = { false }) async throws -> SpeakerEvidence {
        let recordings = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.clip) })
        var manager: OfflineDiarizerManager?
        func infer(_ audio: [Float]) async throws -> [SpeakerWindows.Voice] {
            if manager == nil {
                manager = Self.manager(try await Self.models())
            }
            guard let manager else { throw OfflineDiarizationError.modelNotLoaded("Community-1") }
            return try await Self.infer(audio, manager: manager).voices
        }
        let windows = windows(store)
        if rebuild {
            return try await windows.rebuild(spans, recordings: recordings, progress: progress, infer: infer)
        }
        return try await windows.active().refine(spans, recordings: recordings, force: force,
                                                progress: progress, shouldYield: shouldYield, infer: infer)
    }

    static func models() async throws -> OfflineDiarizerModels {
        ModelHub.offlineMode = true
        guard installed else { throw OfflineDiarizationError.modelNotLoaded("Community-1") }
        return try await SpeakerModel.cache.load()
    }

    static func manager(_ models: OfflineDiarizerModels, configure: (inout OfflineDiarizerConfig) -> Void = { _ in })
        -> OfflineDiarizerManager {
        var config = OfflineDiarizerConfig.default
        config.segmentation.stepRatio = 0.1
        config.segmentation.batchSize = 8
        config.embedding.batchSize = 8
        config.postProcessing.exclusiveSegments = false
        configure(&config)
        let manager = OfflineDiarizerManager(config: config)
        // An uninitialized manager attempts its own model preparation on first use.
        manager.initialize(models: models)
        return manager
    }

    static func infer(_ audio: [Float], manager: OfflineDiarizerManager) async throws
        -> (voices: [SpeakerWindows.Voice], embeddings: Int) {
        let prepared = try await manager.prepare(audio: audio)
        try Task.checkCancellation()
        let segments = prepared.embeddingCount == 0 ? [] : try manager.cluster(prepared).segments
        let voices = try Self.voices(prepared.features.segmentation, segments: segments, count: audio.count)
        return (voices, prepared.embeddingCount)
    }

    // Community-1 predicts the number of active voices per frame before
    // clustering. A short utterance can be audible even without an embedding.
    private static func voices(_ mask: SegmentationOutput, segments: [TimedSpeakerSegment],
                               count: Int) throws -> [SpeakerWindows.Voice] {
        guard mask.frameDuration > 0, mask.frameDuration.isFinite, !mask.speakerWeights.isEmpty,
              mask.chunkOffsets.count == mask.speakerWeights.count else { throw StoreError.invalidResult }
        let duration = SpeakerWindows.seconds(count)
        let size = Int(ceil(duration / mask.frameDuration))
        var votes = [Int](repeating: 0, count: size)
        var totals = votes
        for (offset, frames) in zip(mask.chunkOffsets, mask.speakerWeights) {
            let start = Int((offset / mask.frameDuration).rounded())
            for (index, speakers) in frames.enumerated() where start + index < size {
                votes[start + index] += speakers.reduce(0) { $0 + ($1 > 0.5 ? 1 : 0) }
                totals[start + index] += 1
            }
        }
        let activity = zip(votes, totals).map { votes, total in
            total == 0 ? 0 : Int((Double(votes) / Double(total)).rounded(.toNearestOrEven))
        }
        let labels = segments.compactMap { segment -> SpeakerWindows.Voice? in
            let start = max(0, SpeakerWindows.frame(Double(segment.startTimeSeconds)))
            let end = min(count, SpeakerWindows.frame(Double(segment.endTimeSeconds)))
            guard start < end else { return nil }
            // A zero-vote cluster assignment is a tie-break, not a match.
            return SpeakerWindows.Voice(start..<end, segment.qualityScore >= 0.5 ? segment.speakerId : nil)
        }
        return SpeakerWindows.classify(activity, frameDuration: mask.frameDuration, labels: labels, count: count)
    }
}
