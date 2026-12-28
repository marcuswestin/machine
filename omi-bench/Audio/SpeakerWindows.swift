import AVFoundation
import CryptoKit

// A window's clock counts decoded samples. A verified pause takes no samples,
// so projecting back to the source preserves the real elapsed time.
struct SpeakerWindows {
    static let rate = 16_000
    static let length = 300 * rate
    static let overlap = 60 * rate
    static let step = length - overlap

    struct Slice: Codable, Equatable {
        let recording: UUID
        let frames: Range<Int>
        var count: Int { frames.count }
    }

    struct Window {
        let start: Int
        let slices: [Slice]
        var count: Int { slices.reduce(0) { $0 + $1.count } }
    }

    struct Voice: Codable, Equatable {
        let frames: Range<Int>
        let speaker: String?
        let overlap: Bool

        init(_ frames: Range<Int>, _ speaker: String?, overlap: Bool = false) {
            self.frames = frames
            self.speaker = speaker
            self.overlap = overlap
        }
    }

    let store: RecordingStore
    let version: String

    // A rebuild writes a separate set of windows. Until all inference succeeds
    // the previous evidence remains usable, including after interruption.
    private var selection: URL { store.root.appendingPathComponent(".speaker-windows/active") }

    func active() throws -> SpeakerWindows {
        do {
            let data = try Data(contentsOf: selection)
            let pass = try JSONDecoder().decode(UUID.self, from: data)
            return SpeakerWindows(store: store, version: version + "/" + pass.uuidString)
        } catch CocoaError.fileReadNoSuchFile { return self }
    }

    func rebuild(_ spans: [TimelineSpan], recordings: [UUID: Recording],
                 progress: @Sendable (Set<UUID>, Int) -> Void = { _, _ in },
                 infer: ([Float]) async throws -> [Voice]) async throws -> SpeakerEvidence {
        let pass = UUID()
        let fresh = SpeakerWindows(store: store, version: version + "/" + pass.uuidString)
        let evidence = try await fresh.refine(spans, recordings: recordings, force: true,
                                              progress: progress, infer: infer)
        try Task.checkCancellation()
        guard !evidence.covered.isEmpty else { throw StoreError.invalidResult }
        try JSONEncoder().encode(pass).write(to: selection, options: .atomic)
        return evidence
    }

    static func frame(_ seconds: Double) -> Int {
        Int((seconds * Double(rate)).rounded())
    }

    static func seconds(_ frame: Int) -> Double {
        Double(frame) / Double(rate)
    }

    // Each chain starts a new speaker namespace. A gap, uncertain clock or
    // unresolved overlap must never supply evidence for matching two voices.
    static func chains(_ spans: [TimelineSpan]) throws -> [[TimelineSpan]] {
        var chains: [[TimelineSpan]] = []
        for span in spans {
            let source = span.source
            guard source.start >= 0, source.end > source.start,
                  source.end < Double(Int.max / rate) else { throw StoreError.invalidAudio }
            guard frame(source.end) > frame(source.start) else { continue }
            if chains.isEmpty || (span.continuity != .contiguous && span.continuity != .pause) {
                chains.append([])
            }
            chains[chains.count - 1].append(span)
        }
        return chains
    }

    static func plan(_ chain: [TimelineSpan]) -> [Window] {
        var windows: [Window] = []
        var slices: [Slice] = []
        var start = 0
        var count = 0
        for span in chain {
            let source = span.source
            var offset = frame(source.start)
            let end = frame(source.end)
            while offset < end {
                if count == length {
                    windows.append(Window(start: start, slices: slices))
                    slices = trim(slices, to: step..<length)
                    start += step
                    count = overlap
                }
                let amount = min(end - offset, length - count)
                if let last = slices.last, last.recording == source.recordingID, last.frames.upperBound == offset {
                    slices[slices.count - 1] = Slice(recording: source.recordingID,
                                                    frames: last.frames.lowerBound..<(offset + amount))
                } else {
                    slices.append(Slice(recording: source.recordingID, frames: offset..<(offset + amount)))
                }
                offset += amount
                count += amount
            }
        }
        if count > 0 { windows.append(Window(start: start, slices: slices)) }
        return windows
    }

    private static func trim(_ slices: [Slice], to range: Range<Int>) -> [Slice] {
        var offset = 0
        return slices.compactMap { slice in
            defer { offset += slice.count }
            let section = range.clamped(to: offset..<(offset + slice.count))
            guard !section.isEmpty else { return nil }
            let start = slice.frames.lowerBound + section.lowerBound - offset
            return Slice(recording: slice.recording, frames: start..<(start + section.count))
        }
    }

    func samples(_ window: Window, recordings: [UUID: Recording]) throws -> [Float] {
        guard window.count <= Self.length else { throw StoreError.invalidAudio }
        var audio: [Float] = []
        audio.reserveCapacity(window.count)
        for slice in window.slices {
            try Task.checkCancellation()
            guard let clip = recordings[slice.recording] else { throw StoreError.invalidAudio }
            let file = try AVAudioFile(forReading: store.wav(clip))
            defer { file.close() }
            guard file.fileFormat.sampleRate == Double(Self.rate), file.fileFormat.channelCount == 1,
                  file.length == Self.frame(clip.duration), slice.frames.lowerBound >= 0,
                  slice.frames.upperBound <= file.length,
                  let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: 16_384)
            else { throw StoreError.invalidAudio }
            file.framePosition = AVAudioFramePosition(slice.frames.lowerBound)
            var remaining = slice.count
            while remaining > 0 {
                try Task.checkCancellation()
                let count = min(buffer.frameCapacity, AVAudioFrameCount(remaining))
                try file.read(into: buffer, frameCount: count)
                guard buffer.frameLength == count, let channel = buffer.floatChannelData?[0]
                else { throw StoreError.invalidAudio }
                audio.append(contentsOf: UnsafeBufferPointer(start: channel, count: Int(count)))
                remaining -= Int(count)
            }
        }
        return audio
    }

    // Keep the union of speech masks and labeled segments. A simultaneous
    // interval counts once and cannot vote for either speaker in a match.
    static func classify(_ activity: [Int], frameDuration: Double, labels: [Voice], count: Int) -> [Voice] {
        var changes: [Int: Int] = [:]
        for index in activity.indices where index == 0 || activity[index] != activity[index - 1] {
            changes[frame(Double(index) * frameDuration)] = activity[index]
        }
        var edges = Set(changes.keys)
        edges.insert(count)
        for label in labels {
            edges.insert(label.frames.lowerBound)
            edges.insert(label.frames.upperBound)
        }
        let sorted = edges.sorted()
        let labels = labels.sorted { $0.frames.lowerBound < $1.frames.lowerBound }
        var active: [Voice] = []
        var index = 0
        var detected = 0
        var voices: [Voice] = []
        for (start, end) in zip(sorted, sorted.dropFirst()) where start < count {
            detected = changes[start] ?? detected
            active.removeAll { $0.frames.upperBound <= start }
            while index < labels.count && labels[index].frames.lowerBound == start {
                active.append(labels[index])
                index += 1
            }
            guard detected > 0 || !active.isEmpty else { continue }
            let overlap = detected > 1 || active.count > 1
            append(Voice(start..<end, overlap ? nil : active.first?.speaker, overlap: overlap), to: &voices)
        }
        return voices
    }

    // Cache only local speech intervals, including empty results. Changing
    // transcripts reprojects the same audio onto new run IDs without inference.
    private struct Result: Codable {
        let slices: [Slice]
        let voices: [Voice]
        var count: Int { slices.reduce(0) { $0 + $1.count } }
    }

    private func cache(_ window: Window) -> URL {
        let first = window.slices[0]
        let key = "\(version)/\(first.recording)/\(first.frames.lowerBound)"
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return store.root.appendingPathComponent(".speaker-windows/\(name).json")
    }

    private func read(_ window: Window) throws -> Result? {
        let data: Data
        do {
            data = try Data(contentsOf: cache(window))
        } catch CocoaError.fileReadNoSuchFile {
            return nil
        }
        let result = try JSONDecoder().decode(Result.self, from: data)
        guard result.slices.allSatisfy({ $0.frames.lowerBound >= 0 && $0.count <= Self.length }),
              result.count > 0, result.count <= Self.length,
              Self.valid(result.voices, count: result.count)
        else { throw StoreError.invalidResult }
        guard result.count <= window.count, Self.trim(window.slices, to: 0..<result.count) == result.slices
        else { return nil }
        return result
    }

    private static func valid(_ voices: [Voice], count: Int) -> Bool {
        var end = 0
        for voice in voices {
            guard voice.frames.lowerBound >= end, !voice.frames.isEmpty, voice.frames.upperBound <= count,
                  voice.speaker?.isEmpty != true, !voice.overlap || voice.speaker == nil else { return false }
            end = voice.frames.upperBound
        }
        return true
    }

    func refine(_ spans: [TimelineSpan], recordings: [UUID: Recording], force: Bool,
                progress: @Sendable (Set<UUID>, Int) -> Void = { _, _ in },
                shouldYield: @Sendable () async -> Bool = { false },
                infer: ([Float]) async throws -> [Voice]) async throws -> SpeakerEvidence {
        let chains = try Self.chains(spans)
        var pending: [Window] = []
        for (index, chain) in chains.enumerated() {
            for window in Self.plan(chain) {
                try Task.checkCancellation()
                let previous = try read(window)?.count ?? 0
                guard previous < window.count else { continue }
                // Let an open tail grow before reclustering it. Closed chains
                // and full windows are ready even during a periodic refresh.
                let open = index == chains.count - 1 && window.count < Self.length
                let shared = window.start == 0 ? 0 : Self.overlap
                if open && !force && window.count - max(previous, shared) < Self.overlap { continue }
                pending.append(window)
            }
        }
        for (index, window) in pending.enumerated() {
            try Task.checkCancellation()
            let ids = Set(window.slices.map(\.recording))
            progress(ids, index * 100 / pending.count)
            let voices = try await infer(samples(window, recordings: recordings))
            try Task.checkCancellation()
            guard Self.valid(voices, count: window.count) else { throw StoreError.invalidResult }
            let url = cache(window)
            try store.files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(Result(slices: window.slices, voices: voices))
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            progress(ids, (index + 1) * 100 / pending.count)
            if await shouldYield() { return try cached(spans) }
        }
        return try cached(spans)
    }

    func cached(_ spans: [TimelineSpan]) throws -> SpeakerEvidence {
        var evidence = SpeakerEvidence()
        for chain in try Self.chains(spans) {
            var voices: [Voice] = []
            var covered = 0
            for window in Self.plan(chain) {
                try Task.checkCancellation()
                guard let result = try read(window) else { break }
                let first = window.slices[0]
                let namespace = "\(first.recording):\(first.frames.lowerBound)"
                let next = result.voices.map { voice in
                    Voice((voice.frames.lowerBound + window.start)..<(voice.frames.upperBound + window.start),
                          voice.speaker.map { "\(namespace):\($0)" }, overlap: voice.overlap)
                }
                Self.reconcile(&voices, next, shared: window.start..<covered)
                covered = window.start + result.count
                if result.count < window.count { break }
            }
            Self.project(voices, covered: covered, onto: chain, into: &evidence)
        }
        return evidence
    }

    private struct Cell {
        let frames: Range<Int>
        let old: Voice?
        let new: Voice?
    }

    // Require at least two seconds of shared solo speech and 80% agreement
    // in both directions. Splits, merges and weak matches remain unknown.
    private static func matches(_ cells: [Cell]) -> [String: String] {
        var oldTime: [String: Int] = [:]
        var newTime: [String: Int] = [:]
        var common: [String: [String: Int]] = [:]
        for cell in cells {
            let count = cell.frames.count
            if let old = cell.old?.speaker { oldTime[old, default: 0] += count }
            if let new = cell.new?.speaker { newTime[new, default: 0] += count }
            if let old = cell.old?.speaker, let new = cell.new?.speaker {
                common[new, default: [:]][old, default: 0] += count
            }
        }
        var pairs: [String: String] = [:]
        for (new, counts) in common {
            for (old, count) in counts where count >= 2 * rate &&
                count * 5 >= oldTime[old, default: 0] * 4 && count * 5 >= newTime[new, default: 0] * 4 {
                pairs[new] = old
            }
        }
        return pairs
    }

    // Partition the shared audio at every turn boundary. Keep the union of
    // speech, including a turn heard only by one window, exactly once.
    static func reconcile(_ voices: inout [Voice], _ next: [Voice], shared: Range<Int>) {
        guard !shared.isEmpty else { voices.append(contentsOf: next); return }
        var old: [Voice] = []
        while let last = voices.last, last.frames.upperBound > shared.lowerBound {
            old.append(voices.removeLast())
        }
        old.reverse()
        if let first = old.first, first.frames.lowerBound < shared.lowerBound {
            voices.append(Voice(first.frames.lowerBound..<shared.lowerBound, first.speaker, overlap: first.overlap))
        }

        var edges = Set([shared.lowerBound, shared.upperBound])
        for voice in old + next.prefix(while: { $0.frames.lowerBound < shared.upperBound }) {
            edges.insert(max(shared.lowerBound, voice.frames.lowerBound))
            edges.insert(min(shared.upperBound, voice.frames.upperBound))
        }
        var a = 0
        var b = 0
        var cells: [Cell] = []
        let sorted = edges.sorted()
        for (start, end) in zip(sorted, sorted.dropFirst()) {
            while a < old.count && old[a].frames.upperBound <= start { a += 1 }
            while b < next.count && next[b].frames.upperBound <= start { b += 1 }
            let before = a < old.count && old[a].frames.contains(start) ? old[a] : nil
            let after = b < next.count && next[b].frames.contains(start) ? next[b] : nil
            cells.append(Cell(frames: start..<end, old: before, new: after))
        }

        let pairs = matches(cells)
        let observed = Set(cells.compactMap { $0.old != nil ? $0.new?.speaker : nil })
        func mapped(_ voice: Voice) -> String? {
            guard let id = voice.speaker else { return nil }
            return observed.contains(id) ? pairs[id] : id
        }
        for cell in cells {
            guard cell.old != nil || cell.new != nil else { continue }
            let overlap = cell.old?.overlap == true || cell.new?.overlap == true
            let new = cell.new.flatMap(mapped)
            let speaker = cell.old == nil ? new : cell.old?.speaker
            let agreed = cell.new == nil || speaker == new
            append(Voice(cell.frames, agreed && !overlap ? speaker : nil, overlap: overlap), to: &voices)
        }
        for voice in next where voice.frames.upperBound > shared.upperBound {
            let start = max(voice.frames.lowerBound, shared.upperBound)
            append(Voice(start..<voice.frames.upperBound, mapped(voice), overlap: voice.overlap), to: &voices)
        }
    }

    static func append(_ voice: Voice, to voices: inout [Voice]) {
        if let last = voices.last, last.frames.upperBound == voice.frames.lowerBound,
           last.speaker == voice.speaker, last.overlap == voice.overlap {
            voices[voices.count - 1] = Voice(last.frames.lowerBound..<voice.frames.upperBound,
                                           voice.speaker, overlap: voice.overlap)
        } else {
            voices.append(voice)
        }
    }

    private static func project(_ voices: [Voice], covered: Int, onto chain: [TimelineSpan],
                                into evidence: inout SpeakerEvidence) {
        var offset = 0
        var index = 0
        for span in chain where offset < covered {
            let source = span.source
            let start = frame(source.start)
            let end = min(covered, offset + frame(source.end) - start)
            func range(_ frames: Range<Int>) -> SourceRange {
                SourceRange(recordingID: source.recordingID, runID: source.runID,
                            start: frames.lowerBound == offset ? source.start : seconds(start + frames.lowerBound - offset),
                            end: start + frames.upperBound - offset == frame(source.end)
                                ? source.end : seconds(start + frames.upperBound - offset))
            }
            let section = offset..<end
            evidence.covered.append(range(section))
            while index < voices.count && voices[index].frames.lowerBound < end {
                let voice = voices[index]
                let part = voice.frames.clamped(to: section)
                if !part.isEmpty {
                    evidence.turns.append(SpeechTurn(source: range(part), speaker: voice.speaker,
                                                     overlap: voice.overlap))
                }
                if voice.frames.upperBound > end { break }
                index += 1
            }
            offset = end
        }
    }
}
