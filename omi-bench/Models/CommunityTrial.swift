#if DEBUG
import FluidAudio
import Foundation

// A fixed in-memory snapshot. Only aggregate counts and durations leave the
// trial. Never call refine/rebuild, which publish evidence to the live archive.
enum CommunityTrial {
    private typealias Voice = SpeakerWindows.Voice
    private typealias Window = SpeakerWindows.Window

    private struct Line {
        let frames: Range<Int>
        let run: UUID
        let speaker: String?
        var short: Bool { (4_000...32_000).contains(frames.count) } // 0.25–2 seconds
    }

    private struct Sample {
        let windows: [Window]
        let lines: [Line]
        let blocks: Int
        var count: Int { windows.last.map { $0.start + $0.count } ?? 0 }
    }

    private struct Block {
        let chain: Int
        let frames: Range<Int>
        let replies: Int
        let short: Int
        let speech: Int
    }

    private struct Pair {
        let index: Int
        let acrossRecordings: Bool
        let same: Bool?
        let reply: Bool
    }

    private struct Transitions: Encodable {
        var assignedPairs = 0
        var changes = 0
        var comparablePairs = 0
        var changedPairs = 0
        var gainedPairs = 0
        var lostPairs = 0
    }

    private struct Metrics: Encodable {
        var seconds = 0.0
        var embeddings = 0
        var speakerClusters = 0
        var mixedWindows = 0
        var speechSeconds = 0.0
        var assignedSeconds = 0.0
        var overlapSeconds = 0.0
        var assignedLines = 0
        var shortAssigned = 0
        var separatedReplies = 0
        var sameSpeakerSplits = 0
        var differentSpeakerMerges = 0
        var gainedLines = 0
        var lostLines = 0
        var gainedShortLines = 0
        var lostShortLines = 0
        var changedPairs = 0
        var withinRecording = Transitions()
        var acrossRecordings = Transitions()
    }

    private struct Report: Encodable {
        var status = "selecting"
        var elapsed = 0.0
        var recordings = 0
        var transcribed = 0
        var spans = 0
        var eligibleBlocks = 0
        var eligibleLines = 0
        var eligibleShortLines = 0
        var eligibleShortReplies = 0
        var blocks = 0
        var windows = 0
        var completed = 0
        var audioSeconds = 0.0
        var inferenceAudioSeconds = 0.0
        var asrLines = 0
        var shortLines = 0
        var shortReplies = 0
        var sameSpeakerPairs = 0
        var differentSpeakerPairs = 0
        var withinRecordingPairs = 0
        var acrossRecordingPairs = 0
        var excludedBoundaryPairs = 0
        var baseline = Metrics()
        var minimum025 = Metrics()
        var active005 = Metrics()
    }

    static func run(store: RecordingStore) async {
        let output = URL.documentsDirectory.appendingPathComponent("community-qa.json")
        let start = ProcessInfo.processInfo.systemUptime
        var report = Report()
        func save(_ state: String) {
            report.status = state
            report.elapsed = ProcessInfo.processInfo.systemUptime - start
            do {
                try JSONEncoder().encode(report).write(to: output, options: .atomic)
            } catch {
                NSLog("Community-1 comparison report unavailable")
            }
        }
        save("selecting")
        do {
            // Launch can precede the first active scene. Read the committed
            // library directly without awaiting or mutating the live scheduler.
            let library = try await Task.detached(priority: .utility) {
                try Conversation.load(store).filter { !$0.clip.source.hasPrefix("Synthetic · ") }
            }.value
            report.recordings = library.count
            report.transcribed = library.filter { $0.run != nil }.count
            let spans = try Timeline.load(library, store: store)
            report.spans = spans.count
            let items = Dictionary(uniqueKeysWithValues: library.map { ($0.id, $0) })
            let samples = try select(spans, items: items, report: &report)
            guard !samples.isEmpty else { save("no eligible speech"); return }
            report.windows = samples.reduce(0) { $0 + $1.windows.count }
            save("loading")
            let models = try await JointSpeakers.models()
            let baseline = JointSpeakers.manager(models)
            let minimum = JointSpeakers.manager(models) { $0.embedding.minSegmentDurationSeconds = 0.25 }
            let active = JointSpeakers.manager(models) { $0.embedding.minActiveRatio = 0.05 }
            let windows = SpeakerWindows(store: store, version: "read-only")
            let recordings = items.mapValues(\.clip)
            for sample in samples {
                try Task.checkCancellation()
                let audio = try sample.windows.map { try windows.samples($0, recordings: recordings) }
                report.blocks += sample.blocks
                report.audioSeconds += SpeakerWindows.seconds(sample.count)
                report.inferenceAudioSeconds += SpeakerWindows.seconds(audio.reduce(0) { $0 + $1.count })
                report.asrLines += sample.lines.count
                report.shortLines += sample.lines.filter(\.short).count
                for pair in pairs(sample.lines) {
                    if pair.acrossRecordings { report.acrossRecordingPairs += 1 }
                    else { report.withinRecordingPairs += 1 }
                    if pair.same == true { report.sameSpeakerPairs += 1 }
                    if pair.same == false { report.differentSpeakerPairs += 1 }
                    if pair.reply { report.shortReplies += 1 }
                }
                save("baseline")
                let reference = try await measure(audio, sample, baseline, into: &report.baseline)
                save("minimum025")
                _ = try await measure(audio, sample, minimum, reference: reference, into: &report.minimum025)
                save("active005")
                _ = try await measure(audio, sample, active, reference: reference, into: &report.active005)
                report.completed += sample.windows.count
            }
            save("complete")
        } catch {
            save(Task.isCancelled ? "cancelled" : "failed")
        }
    }

    // Sample on the decoded clock, once per chain. A reply and the line
    // before it may straddle a minute boundary, so keep both blocks.
    private static func select(_ spans: [TimelineSpan], items: [UUID: Conversation],
                               report: inout Report) throws -> [Sample] {
        let chains = try SpeakerWindows.chains(spans)
        let minute = 60 * SpeakerWindows.rate
        var blocks = [Block]()
        var transcripts = [[Line]]()
        for (index, chain) in chains.enumerated() {
            var lines = [Line]()
            var count = 0
            for span in chain {
                let source = span.source
                let start = SpeakerWindows.frame(source.start)
                let end = SpeakerWindows.frame(source.end)
                defer { count += end - start }
                guard let run = items[source.recordingID]?.run, run.id == source.runID else { continue }
                for segment in run.segments where !segment.text.isEmpty {
                    let a = SpeakerWindows.frame(segment.start)
                    let b = SpeakerWindows.frame(segment.end)
                    guard start <= a, a < b, b <= end else { continue }
                    lines.append(Line(frames: (count + a - start)..<(count + b - start),
                                      run: run.id, speaker: segment.speaker))
                }
            }
            transcripts.append(lines)
            report.eligibleLines += lines.count
            report.eligibleShortLines += lines.filter(\.short).count
            let replies = pairs(lines).filter(\.reply)
            report.eligibleShortReplies += replies.count
            for start in stride(from: 0, to: count, by: minute) {
                let frames = start..<min(count, start + minute)
                let spoken = lines.filter { $0.frames.overlaps(frames) }
                guard !spoken.isEmpty else { continue }
                let needed = replies.filter {
                    lines[$0.index - 1].frames.overlaps(frames) || lines[$0.index].frames.overlaps(frames)
                }
                blocks.append(Block(chain: index, frames: frames, replies: needed.count,
                                    short: spoken.filter(\.short).count, speech: spoken.count))
            }
        }
        report.eligibleBlocks = blocks.count
        let chosen = choose(blocks)
        var samples = [Sample]()
        var start = 0
        while start < chosen.count {
            let first = chosen[start]
            var end = start + 1
            while end < chosen.count && chosen[end].chain == first.chain &&
                chosen[end].frames.lowerBound == chosen[end - 1].frames.upperBound { end += 1 }
            let section = first.frames.lowerBound..<chosen[end - 1].frames.upperBound
            let lines = transcripts[first.chain].compactMap { line -> Line? in
                guard section.lowerBound <= line.frames.lowerBound, line.frames.upperBound <= section.upperBound
                else { return nil }
                let start = line.frames.lowerBound - section.lowerBound
                return Line(frames: start..<(start + line.frames.count), run: line.run, speaker: line.speaker)
            }
            if !lines.isEmpty {
                let windows = SpeakerWindows.plan(cut(chains[first.chain], to: section))
                samples.append(Sample(windows: windows, lines: lines, blocks: end - start))
            }
            start = end
        }
        report.excludedBoundaryPairs = max(0, samples.count - 1)
        return samples
    }

    private static func choose(_ blocks: [Block]) -> [Block] {
        guard blocks.count > 20 else { return blocks }
        let priority = blocks.indices.filter { blocks[$0].replies > 0 }.sorted {
            blocks[$0].replies > blocks[$1].replies
        }
        var chosen = Set(priority.prefix(20))
        // Complete a production-length window around selected replies when
        // possible. Keep the remaining budget for speech from other times.
        let width = SpeakerWindows.length / (60 * SpeakerWindows.rate)
        let candidates = blocks.indices.compactMap { start -> Range<Int>? in
            let end = start + width
            guard end <= blocks.count, blocks[start].chain == blocks[end - 1].chain,
                  blocks[end - 1].frames.upperBound - blocks[start].frames.lowerBound == SpeakerWindows.length
            else { return nil }
            let range = start..<end
            return range.filter { !chosen.contains($0) }.count <= 20 - chosen.count ? range : nil
        }
        if let window = candidates.max(by: { a, b in
            a.reduce(0) { $0 + blocks[$1].replies } < b.reduce(0) { $0 + blocks[$1].replies }
        }) {
            chosen.formUnion(window)
        }
        // Spread the remaining sample across the recording history. Within
        // each band favor a block with short speech and its adjacent context.
        let remaining = blocks.indices.filter { !chosen.contains($0) }
        let slots = 20 - chosen.count
        for index in 0..<slots {
            let lower = index * remaining.count / slots
            let upper = (index + 1) * remaining.count / slots
            let best = remaining[lower..<upper].max { a, b in
                let x = blocks[a], y = blocks[b]
                if x.short != y.short { return x.short < y.short }
                return x.speech < y.speech
            }
            if let best { chosen.insert(best) }
        }
        return chosen.sorted().map { blocks[$0] }
    }

    private static func cut(_ chain: [TimelineSpan], to frames: Range<Int>) -> [TimelineSpan] {
        var offset = 0
        return chain.compactMap { span in
            let source = span.source
            let start = SpeakerWindows.frame(source.start)
            let count = SpeakerWindows.frame(source.end) - start
            defer { offset += count }
            let part = frames.clamped(to: offset..<(offset + count))
            guard !part.isEmpty else { return nil }
            let range = SourceRange(recordingID: source.recordingID, runID: source.runID,
                                    start: SpeakerWindows.seconds(start + part.lowerBound - offset),
                                    end: SpeakerWindows.seconds(start + part.upperBound - offset))
            return TimelineSpan(source: range, date: span.date, position: span.position, continuity: span.continuity)
        }
    }

    // Compare local ASR labels only within one run. Cross-recording pairs
    // can still measure changes in the joint model's own speaker assignments.
    private static func pairs(_ lines: [Line]) -> [Pair] {
        lines.indices.dropFirst().map { i in
            let a = lines[i - 1], b = lines[i]
            let gap = b.frames.lowerBound - a.frames.upperBound
            var same: Bool?
            if a.run == b.run, let first = a.speaker, let second = b.speaker, gap >= 0 {
                same = first == second
            }
            return Pair(index: i, acrossRecordings: a.run != b.run, same: same,
                        reply: same == false && b.short && gap <= 3 * SpeakerWindows.rate)
        }
    }

    private static func measure(_ audio: [[Float]], _ sample: Sample, _ manager: OfflineDiarizerManager,
                                reference: [String?]? = nil, into result: inout Metrics) async throws -> [String?] {
        let start = ProcessInfo.processInfo.systemUptime
        var voices = [Voice]()
        var covered = 0
        for (window, input) in zip(sample.windows, audio) {
            let prediction = try await JointSpeakers.infer(input, manager: manager)
            result.embeddings += prediction.embeddings
            if Set(prediction.voices.compactMap(\.speaker)).count > 1 { result.mixedWindows += 1 }
            let next = prediction.voices.map { voice in
                Voice((window.start + voice.frames.lowerBound)..<(window.start + voice.frames.upperBound),
                      voice.speaker.map { "\(window.start):\($0)" }, overlap: voice.overlap)
            }
            SpeakerWindows.reconcile(&voices, next, shared: window.start..<covered)
            covered = window.start + window.count
        }
        result.seconds += ProcessInfo.processInfo.systemUptime - start
        let clusters = Set(voices.compactMap(\.speaker)).count
        result.speakerClusters += clusters
        for voice in voices {
            let duration = SpeakerWindows.seconds(voice.frames.count)
            result.speechSeconds += duration
            if voice.speaker != nil { result.assignedSeconds += duration }
            if voice.overlap { result.overlapSeconds += duration }
        }
        let lines = sample.lines
        let labels = lines.map { line -> String? in
            var votes = [String: Int]()
            for voice in voices {
                guard let speaker = voice.speaker else { continue }
                votes[speaker, default: 0] += voice.frames.clamped(to: line.frames).count
            }
            return votes.first { $0.value * 2 > line.frames.count }?.key
        }
        for i in lines.indices {
            if labels[i] != nil {
                result.assignedLines += 1
                if lines[i].short { result.shortAssigned += 1 }
            }
            if let reference {
                if reference[i] == nil && labels[i] != nil {
                    result.gainedLines += 1
                    if lines[i].short { result.gainedShortLines += 1 }
                }
                if reference[i] != nil && labels[i] == nil {
                    result.lostLines += 1
                    if lines[i].short { result.lostShortLines += 1 }
                }
            }
        }
        for pair in pairs(lines) {
            let i = pair.index
            let changed = relation(labels, i)
            let previous = reference.flatMap { relation($0, i) }
            if pair.acrossRecordings {
                count(changed, previous: previous, comparing: reference != nil, into: &result.acrossRecordings)
            } else {
                count(changed, previous: previous, comparing: reference != nil, into: &result.withinRecording)
            }
            if let changed, let previous, changed != previous { result.changedPairs += 1 }
            guard let a = labels[i - 1], let b = labels[i] else { continue }
            if pair.same == true && a != b { result.sameSpeakerSplits += 1 }
            if pair.same == false && a == b { result.differentSpeakerMerges += 1 }
            if pair.reply && a != b { result.separatedReplies += 1 }
        }
        return labels
    }

    private static func relation(_ labels: [String?], _ index: Int) -> Bool? {
        guard let first = labels[index - 1], let second = labels[index] else { return nil }
        return first != second
    }

    private static func count(_ changed: Bool?, previous: Bool?, comparing: Bool, into result: inout Transitions) {
        if changed != nil { result.assignedPairs += 1 }
        if changed == true { result.changes += 1 }
        guard comparing else { return }
        if let changed, let previous {
            result.comparablePairs += 1
            if changed != previous { result.changedPairs += 1 }
        } else if changed != nil { result.gainedPairs += 1 }
        else if previous != nil { result.lostPairs += 1 }
    }
}
#endif
