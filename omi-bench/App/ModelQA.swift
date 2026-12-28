#if DEBUG
import CryptoKit
import Foundation

// An isolated device run. Only the staged fixtures supply audio, reference
// words and capture timing. Never put recognized or generated text in the report.
@MainActor
func runModelQA(folder: String = "model-qa") async {
    let report = URL.documentsDirectory.appendingPathComponent("model-qa.json")
    let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    defer { try? FileManager.default.removeItem(at: root) }
    var result = ModelQA.Report()
    let start = ProcessInfo.processInfo.systemUptime
    do {
        let qa = try ModelQA(folder: folder, root: root)
        try await qa.run(&result)
    } catch {
        result.error = ModelQA.failure(error)
    }
    result.elapsed = ProcessInfo.processInfo.systemUptime - start
    let encoder = JSONEncoder()
    encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
    do {
        try encoder.encode(result).write(to: report, options: .atomic)
    } catch {
        NSLog("Model QA report failed to save: %@", ModelQA.failure(error))
    }
}

private struct ModelQA {
    struct Report: Encodable {
        var elapsed = 0.0
        var parakeet: String?
        var community: String?
        var jointSeconds: Double?
        var latvian: String?
        var clips: [ClipResult] = []
        var groups: [GroupResult] = []
        var expectedOpeningCut: Double?
        var observedOpeningCut: Double?
        let expectedMainKinds: [GroupKind] = [.monologue, .conversation, .monologue]
        var mainKinds: [GroupKind] = []
        var mainWordsPreserved: Bool?
        var error: String?
    }

    struct ClipResult: Encodable {
        let name: String
        let locale: String
        let duration: Double
        let expectedVoices: [String]
        let expectedWords: Int
        let expectedOverlap: Double
        var importSeconds: Double?
        var asrSeconds: Double?
        var recognizedWords: Int?
        var wordEdits: Int?
        var asrTurns: Int?
        var asrSpeakers: Int?
        var jointTurns: Int?
        var jointSpeakers: Int?
        var overlapSeconds: Double?
        var overlapHitSeconds: Double?
        var turns: [TurnResult] = []
        var error: String?
    }

    struct TurnResult: Encodable {
        let start: Double
        let end: Double
        let expectedVoice: String
        let dominantSpeaker: Int?
        let labeledSeconds: Double
        let dominantSeconds: Double
        let expectedWords: Int
        let recognizedWords: Int?
        let matchedWords: Int?
        let wordEdits: Int?
    }

    struct GroupResult: Encodable {
        let kind: GroupKind
        let ranges: [RangeResult]
        let words: Int
        let lines: Int
        var analysisSeconds: Double?
        var summaryWords: Int?
        var topics: Int?
        var moments: Int?
        var playableMoments: Int?
        var error: String?
    }

    struct RangeResult: Encodable {
        let clip: String
        let start: Double
        let end: Double
    }

    private struct Manifest: Decodable {
        let clips: [Clip]
    }

    private struct Clip: Decodable {
        let name: String
        let locale: String
        let duration: Double
        let sha256: String
        let turns: [Turn]

        var overlap: Range<Double> {
            guard let first = turns.first, let second = turns.dropFirst().first,
                  second.start < first.end else { return 0..<0 }
            return second.start..<min(first.end, second.end)
        }

        var reference: [String] { turns.flatMap { ModelQA.words($0.text) } }
    }

    private struct Turn: Decodable {
        let voice: String
        let start: Double
        let end: Double
        let text: String
    }

    private let input: URL
    private let store: RecordingStore
    private let clips: [Clip]
    private let main = ["opening", "answer", "reply", "later"]

    init(folder: String, root: URL) throws {
        guard folder == "model-qa" || (folder.hasPrefix("model-qa-") &&
                UUID(uuidString: String(folder.dropFirst("model-qa-".count))) != nil) else {
            throw StoreError.invalidAudio
        }
        input = URL.documentsDirectory.appendingPathComponent(folder)
        let data = try Data(contentsOf: input.appendingPathComponent("manifest.json"))
        clips = try JSONDecoder().decode(Manifest.self, from: data).clips
        let required = main + ["short", "overlap", "swedish"]
        let names = clips.map(\.name)
        guard names == required || names == required + ["latvian"],
              clips[0].turns.count == 2 else { throw StoreError.invalidAudio }
        store = try RecordingStore(root: root)
    }

    static func failure(_ error: Error) -> String {
        // Localized errors can contain arbitrary model output or file paths.
        let issue = error as NSError
        return "\(issue.domain) (\(issue.code))"
    }

    private func importClip(_ clip: Clip) throws -> Recording {
        let url = input.appendingPathComponent(clip.name + ".wav")
        let file = try url.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard file.isRegularFile == true, file.isSymbolicLink != true,
              clip.turns.allSatisfy({ $0.start >= 0 && $0.start < $0.end && $0.end <= clip.duration }) else {
            throw StoreError.invalidAudio
        }
        let digest = try SHA256.hash(data: Data(contentsOf: url)).map { String(format: "%02x", $0) }.joined()
        guard digest == clip.sha256 else { throw StoreError.invalidAudio }
        let recording = try store.importAudio(url, source: "Synthetic · " + clip.name)
        guard abs(recording.duration - clip.duration) < 0.001 else { throw StoreError.invalidAudio }
        return recording
    }

    func run(_ report: inout Report) async throws {
        let engine = ParakeetEngine()
        let status = await engine.status()
        report.parakeet = status == "Installed" ? engine.version : status
        report.community = JointSpeakers.installed ? SpeakerModel.version : "Unavailable"
        report.latvian = clips.contains { $0.name == "latvian" } ? "Staged" : "Skipped · no local voice"
        report.expectedOpeningCut = clips[0].turns[1].start
        var recordings: [Int: Recording] = [:]
        for (index, clip) in clips.enumerated() {
            var result = ClipResult(name: clip.name, locale: clip.locale, duration: clip.duration,
                                    expectedVoices: clip.turns.map(\.voice), expectedWords: clip.reference.count,
                                    expectedOverlap: clip.overlap.upperBound - clip.overlap.lowerBound)
            var start = ProcessInfo.processInfo.systemUptime
            do {
                let recording = try importClip(clip)
                recordings[index] = recording
                result.importSeconds = ProcessInfo.processInfo.systemUptime - start
                if status == "Installed" {
                    start = ProcessInfo.processInfo.systemUptime
                    let segments = try await engine.run(store.wav(recording))
                    let elapsed = ProcessInfo.processInfo.systemUptime - start
                    result.asrSeconds = elapsed
                    let run = Transcript(recording: recording, engine: engine.name, version: engine.version,
                                         elapsed: elapsed, segments: segments)
                    try store.save(run)
                    let recognized = segments.flatMap { Self.words($0.text) }
                    result.recognizedWords = recognized.count
                    result.asrTurns = run.turnCount
                    result.asrSpeakers = run.speakerCount
                    if clip.overlap.isEmpty { result.wordEdits = edits(clip.reference, recognized) }
                }
            } catch {
                result.error = Self.failure(error)
            }
            report.clips.append(result)
        }
        guard JointSpeakers.installed, !recordings.isEmpty else { return }
        let items = try Conversation.load(store)
        let indices = Dictionary(uniqueKeysWithValues: recordings.map { ($0.value.id, $0.key) })
        let timeline = timeline(items: items, indices: indices)
        let start = ProcessInfo.processInfo.systemUptime
        let evidence = try await JointSpeakers().refine(timeline.spans, items: items, store: store)
        report.jointSeconds = ProcessInfo.processInfo.systemUptime - start
        let turns = Dictionary(grouping: evidence.turns, by: \.source.recordingID)
        var speakers: [String: Int] = [:]
        for span in timeline.spans {
            let id = span.source.recordingID
            guard let index = indices[id], let item = items.first(where: { $0.id == id }) else {
                throw StoreError.invalidResult
            }
            let observed = turns[id] ?? []
            for speaker in observed.compactMap(\.speaker) where speakers[speaker] == nil {
                speakers[speaker] = speakers.count + 1
            }
            measure(&report.clips[index], clip: clips[index], turns: observed, speakers: speakers, run: item.run)
        }
        guard status == "Installed" else { return }
        let grouping = BoundaryDetector.evaluate(timeline.spans, items: items, evidence: evidence,
                                                 checks: timeline.checks, now: Date())
        let archive = GroupStore(store)
        let groups = try archive.reconcile(grouping.completed)
        let mainGroups = groups.filter { group in
            group.draft.ranges.contains { (indices[$0.recordingID] ?? main.count) < main.count }
        }
        report.mainKinds = mainGroups.map(\.draft.kind)
        if let first = mainGroups.first, first.draft.kind == .monologue,
           let range = first.draft.ranges.last, indices[range.recordingID] == 0, range.end < clips[0].duration {
            report.observedOpeningCut = range.end
        }
        let original = main.indices.compactMap { index in
            items.first(where: { $0.id == recordings[index]?.id })?.run
        }
        if original.count == main.count {
            let recognized = original.flatMap { $0.segments.flatMap { Self.words($0.text) } }
            let grouped = mainGroups.flatMap { $0.draft.segments.flatMap { Self.words($0.text) } }
            report.mainWordsPreserved = grouped == recognized
        }
        for group in groups {
            let draft = group.draft
            let ranges = try draft.ranges.map { range in
                guard let index = indices[range.recordingID] else { throw StoreError.invalidResult }
                return RangeResult(clip: clips[index].name, start: range.start, end: range.end)
            }
            var result = GroupResult(kind: draft.kind, ranges: ranges,
                                     words: draft.segments.flatMap { Self.words($0.text) }.count,
                                     lines: draft.segments.count)
            if mainGroups.contains(where: { $0.id == group.id }) {
                let start = ProcessInfo.processInfo.systemUptime
                do {
                    let insights = try await LocalAnalysis.analyze(draft)
                    try archive.save(insights, for: group)
                    result.summaryWords = Self.words(insights.summary).count
                    result.topics = insights.topics.count
                    result.moments = insights.events.count
                    result.playableMoments = insights.events.filter { !draft.playback(for: $0).isEmpty }.count
                } catch {
                    result.error = Self.failure(error)
                }
                result.analysisSeconds = ProcessInfo.processInfo.systemUptime - start
            }
            report.groups.append(result)
        }
    }

    // File imports have no ring clock. Simulate a capture schedule with a
    // 135-second break before the last solo, then mute each independent test.
    private func timeline(items: [Conversation], indices: [UUID: Int])
        -> (spans: [TimelineSpan], checks: [CaptureCheck]) {
        let ordered = items.sorted { (indices[$0.id] ?? 0) < (indices[$1.id] ?? 0) }
        let device = UUID()
        var time = Date().addingTimeInterval(-3600)
        var spans: [TimelineSpan] = []
        var checks: [CaptureCheck] = []
        for item in ordered {
            guard let index = indices[item.id] else { continue }
            let position = RingPosition(device: device, ring: 1, next: UInt64(index + 1), dropped: 0)
            let source = SourceRange(recordingID: item.id, runID: item.run?.id, start: 0, end: item.clip.duration)
            let continuity: Continuity
            if index == 0 || index >= main.count {
                continuity = .start
            } else {
                continuity = .pause
                time = time.addingTimeInterval(index == main.count - 1 ? 135 : 1)
            }
            spans.append(TimelineSpan(source: source, date: time, position: position, continuity: continuity))
            time = time.addingTimeInterval(item.clip.duration)
            if index >= main.count - 1 {
                checks.append(CaptureCheck(position: position, time: time, muted: true))
            }
        }
        return (spans, checks)
    }

    private func measure(_ result: inout ClipResult, clip: Clip, turns: [SpeechTurn],
                         speakers: [String: Int], run: Transcript?) {
        let labels = turns.compactMap(\.speaker)
        result.jointSpeakers = Set(labels).count
        result.jointTurns = labels.indices.filter { $0 == 0 || labels[$0] != labels[$0 - 1] }.count
        let overlaps = turns.filter(\.overlap).map(\.source)
        result.overlapSeconds = overlaps.reduce(0) { $0 + $1.end - $1.start }
        result.overlapHitSeconds = overlaps.reduce(0) { total, source in
            total + max(0, min(source.end, clip.overlap.upperBound) - max(source.start, clip.overlap.lowerBound))
        }
        // Concurrent phrases have no single correct word order. Allocate
        // matches from a shared word pool so a word is counted only once.
        var remaining = run?.segments.flatMap { Self.words($0.text) } ?? []
        for expected in clip.turns {
            var durations: [Int: Double] = [:]
            for turn in turns {
                guard let speaker = turn.speaker, let id = speakers[speaker] else { continue }
                let length = min(expected.end, turn.source.end) - max(expected.start, turn.source.start)
                if length > 0 { durations[id, default: 0] += length }
            }
            let best = durations.max { $0.value < $1.value }
            let reference = Self.words(expected.text)
            let recognized = run?.segments.flatMap { $0.units ?? [] }.filter {
                let midpoint = ($0.start + $0.end) / 2
                return midpoint >= expected.start && midpoint < expected.end
            }.flatMap { Self.words($0.text) } ?? []
            let scoreable = run != nil && clip.overlap.isEmpty
            if scoreable { remaining = recognized }
            var matched = 0
            for word in reference {
                if let index = remaining.firstIndex(of: word) {
                    remaining.remove(at: index)
                    matched += 1
                }
            }
            result.turns.append(TurnResult(start: expected.start, end: expected.end, expectedVoice: expected.voice,
                                           dominantSpeaker: best?.key, labeledSeconds: durations.values.reduce(0, +),
                                           dominantSeconds: best?.value ?? 0, expectedWords: reference.count,
                                           recognizedWords: scoreable ? recognized.count : nil,
                                           matchedWords: run == nil ? nil : matched,
                                           wordEdits: scoreable ? edits(reference, recognized) : nil))
        }
    }

    private static func words(_ text: String) -> [String] {
        text.lowercased().split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }

    // Unit cost for a word insertion, deletion or substitution.
    private func edits(_ reference: [String], _ recognized: [String]) -> Int {
        var row = Array(0...recognized.count)
        for (i, word) in reference.enumerated() {
            var next = [i + 1]
            for (j, actual) in recognized.enumerated() {
                next.append(min(next[j] + 1, row[j + 1] + 1, row[j] + (word == actual ? 0 : 1)))
            }
            row = next
        }
        return row[recognized.count]
    }
}
#endif
