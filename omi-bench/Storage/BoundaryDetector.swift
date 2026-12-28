import Foundation

enum BoundaryDetector {
    // Prototype thresholds from ROADMAP.md, in seconds of capture time.
    private static let credibleSpeech = 2.0
    private static let dialogueIdle = 120.0
    private static let soloIdle = 600.0
    // A new utterance after a break supplies stronger boundary evidence
    // than a timer alone. Long exchanges can end at a shorter natural pause.
    private static let dialogueBreak = 30.0
    private static let sustainedDialogue = 300.0
    private static let sustainedBreak = 8.0

    // A caught-up observation can arrive before the bridge finishes decoding
    // the clip. Revisit that head when the recording becomes visible, once.
    static func reachedCheckpoint(_ spans: [TimelineSpan], after previous: [TimelineSpan],
                                  checks: [CaptureCheck]) -> Bool {
        guard !checks.isEmpty, spans != previous else { return false }
        let heads = Set(checks.map(\.position)).subtracting(previous.compactMap(\.position))
        return spans.contains { $0.position.map(heads.contains) == true }
    }

    static func evaluate(_ spans: [TimelineSpan], items: [Conversation], evidence: SpeakerEvidence,
                         checks: [CaptureCheck], now: Date) -> Grouping {
        let runs = Dictionary(grouping: items.flatMap(\.runs), by: \.id)
        let silent = Set(items.filter(\.hasNoRecognizedWords)
            .map(\.id))
        let turns = Dictionary(grouping: evidence.turns, by: \.source.recordingID)
        let coverage = Dictionary(grouping: evidence.covered, by: \.recordingID)
        let checks = Dictionary(grouping: checks.filter { $0.time <= now }, by: \.position)
        let heads = Dictionary(grouping: spans.compactMap(\.position), by: Head.init)
        var result = Result()
        var pendingReview = Set<SourceRange>()
        var offset = 0.0
        var previous: RingPosition?
        var previousEnd: Date?
        var deadline: Date?
        for span in spans {
            // Timeline appends unsequenced imports last. They have no storage
            // head to poll and must not cancel the pendant's inactivity timer.
            defer {
                if span.position != nil { deadline = result.deadline }
            }
            let source = span.source
            let run = source.runID.flatMap { runs[$0]?.first }
            let duration = source.end - source.start
            let sameStream = span.position?.device == previous?.device && span.position?.ring == previous?.ring
            if !sameStream { previousEnd = nil }
            previous = span.position
            let date = span.date.flatMap { start -> Date? in
                guard start.addingTimeInterval(duration) <= now, start >= (previousEnd ?? .distantPast)
                else { return nil }
                // A contiguous record cannot establish a missing interval. The
                // firmware clock and partial-pack allowance are whole seconds.
                if span.continuity == .contiguous, let previousEnd, start.timeIntervalSince(previousEnd) > 2 {
                    return nil
                }
                return start
            }
            let analyzed = covers(source, with: coverage[source.recordingID] ?? [])
            if !analyzed { pendingReview.insert(source) }
            let clip = Clip(span: span, date: date, offset: offset, run: run,
                            turns: analyzed ? turns[source.recordingID] ?? [] : [])
            let speech = clip.speech
            // A transcript without any corresponding speech evidence is a
            // disagreement. Its text must never count as verified silence.
            let noSpeech = source.runID == nil && silent.contains(source.recordingID)
            let covered = analyzed && (noSpeech || (run?.failure == nil && run != nil &&
                (!speech.isEmpty || !clip.hasText)))
            let clockConflict = span.date != nil && date == nil
            let reliable = sameStream && !clockConflict && (span.continuity == .contiguous || span.continuity == .pause)
            if reliable, result.covered, covered, span.continuity == .pause,
               let start = date, let previousEnd, start > previousEnd {
                result.pause(until: start, at: offset, resumed: false)
            }
            if !reliable || !covered || !result.covered || (span.continuity == .pause && date == nil) {
                result.keepCurrent(until: offset)
            }
            result.clips.append(clip)
            result.covered = covered
            offset = clip.end
            previousEnd = clip.endDate
            if date == nil { result.forgetClock() }
            if covered {
                for turn in speech {
                    result.pause(until: turn.date, at: turn.start, resumed: true)
                    result.add(turn)
                }
                // A fully reviewed stretch of saved silence is direct
                // evidence even before the next speaker or head check.
                if noSpeech { result.pause(until: clip.endDate, at: offset, resumed: false) }
            }
            // A checkpoint cannot distinguish conflicting payloads at one head.
            guard covered, let position = span.position, let observations = checks[position],
                  heads[Head(position)]?.count == 1
            else { continue }
            let valid = observations.filter { check in
                span.date.map { check.time >= $0.addingTimeInterval(duration) } ?? true
            }
            if valid.contains(where: \.muted) {
                result.close(until: offset, reason: "Confirmed mute")
            } else if valid.contains(where: { result.inactive(at: $0) }) {
                result.close(until: offset, reason: "Verified inactivity")
            }
        }
        result.keepCurrent(until: offset)
        return Grouping(completed: result.completed, stretches: result.current, deadline: deadline,
                        pendingReview: pendingReview)
    }

    private struct Head: Hashable {
        let device: UUID
        let ring: UInt64
        let next: UInt64

        init(_ position: RingPosition) {
            device = position.device
            ring = position.ring
            next = position.next
        }
    }

    private static func named(_ lines: [GroupLine]) -> [GroupLine] {
        var names: [String: String] = [:]
        return lines.map { line in
            guard let speaker = line.speaker else { return line }
            if names[speaker] == nil { names[speaker] = "Speaker \(names.count + 1)" }
            return GroupLine(source: line.source, text: line.text, speaker: names[speaker])
        }
    }

    private static func covers(_ source: SourceRange, with ranges: [SourceRange]) -> Bool {
        var end = source.start
        for range in ranges.sorted(by: { $0.start < $1.start })
            where range.runID == source.runID && range.start <= end {
            end = max(end, range.end)
        }
        return end >= source.end
    }

    // Offsets on this axis count saved audio only. The capture clock is used separately
    // for pauses, so a missing record can never lengthen a saved interval.
    private struct Clip {
        let span: TimelineSpan
        let date: Date?
        let offset: Double
        let run: Transcript?
        let turns: [SpeechTurn]
        var end: Double { offset + (span.source.end - span.source.start) }
        var endDate: Date? { date?.addingTimeInterval(span.source.end - span.source.start) }
        var hasText: Bool {
            run?.segments.contains {
                !$0.text.isEmpty && $0.start < span.source.end && $0.end > span.source.start
            } == true
        }

        // Timed words can expose long gaps inside a single broad voice mask.
        // Retain a short alignment margin for recognizer timestamp jitter.
        private func recognized(_ run: Transcript) -> [Range<Double>] {
            var ranges = [Range<Double>]()
            for segment in run.segments where !segment.text.isEmpty {
                let words = segment.units?.map { $0.start..<$0.end } ?? [segment.start..<segment.end]
                for word in words where word.overlaps(span.source.start..<span.source.end) {
                    let lower = max(span.source.start, word.lowerBound)
                    let upper = min(span.source.end, word.upperBound)
                    if let last = ranges.last, lower <= last.upperBound {
                        ranges[ranges.count - 1] = last.lowerBound..<max(last.upperBound, upper)
                    } else {
                        ranges.append(lower..<upper)
                    }
                }
            }
            return ranges
        }

        var speech: [Turn] {
            guard let run, run.failure == nil else { return [] }
            let source = span.source
            let support = recognized(run)
            var aligned = turns.flatMap { turn -> [Turn] in
                guard turn.source.runID == source.runID else { return [] }
                return support.compactMap { window in
                    guard window.overlaps(turn.source.start..<turn.source.end) else { return nil }
                    let start = max(source.start, window.lowerBound - 1, turn.source.start)
                    let finish = min(source.end, window.upperBound + 1, turn.source.end)
                    guard start < finish else { return nil }
                    return Turn(start: offset + (start - source.start), end: offset + (finish - source.start),
                                date: date?.addingTimeInterval(start - source.start),
                                speaker: turn.overlap ? nil : turn.speaker)
                }
            }
            // Keep an unmatched recognized phrase as unknown activity. A
            // wholly unsupported transcript remains unresolved for replay.
            guard !aligned.isEmpty else { return [] }
            for window in support where !aligned.contains(where: {
                $0.start < offset + (window.upperBound - source.start) &&
                    offset + (window.lowerBound - source.start) < $0.end
            }) {
                let start = window.lowerBound - source.start
                aligned.append(Turn(start: offset + start, end: offset + (window.upperBound - source.start),
                                    date: date?.addingTimeInterval(start), speaker: nil))
            }
            var speech: [Turn] = []
            for turn in aligned.sorted(by: { $0.start < $1.start }) {
                if let last = speech.last, turn.start < last.end {
                    // Never count simultaneous speakers as alternating turns.
                    let speaker = last.speaker == turn.speaker ? turn.speaker : nil
                    speech[speech.count - 1] = Turn(start: last.start, end: max(last.end, turn.end),
                                                    date: last.date, speaker: speaker)
                } else {
                    speech.append(turn)
                }
            }
            return speech
        }

        func slice(_ interval: Range<Double>) -> SourceRange? {
            let source = span.source
            guard interval.lowerBound < end, interval.upperBound > offset else { return nil }
            let start = interval.lowerBound <= offset ? source.start : source.start + (interval.lowerBound - offset)
            let finish = interval.upperBound >= end ? source.end : source.start + (interval.upperBound - offset)
            return SourceRange(recordingID: source.recordingID, runID: source.runID, start: start, end: finish)
        }

        func lines(in range: SourceRange) -> [GroupLine] {
            guard let run, run.failure == nil else { return [] }
            return run.segments.flatMap { segment -> [GroupLine] in
                let start = max(range.start, segment.start)
                let end = min(range.end, segment.end)
                guard start < end else { return [] }
                let source = SourceRange(recordingID: range.recordingID, runID: range.runID, start: start, end: end)
                let matches = turns.filter {
                    $0.source.runID == range.runID && $0.source.start < end && $0.source.end > start
                }
                if let units = segment.units {
                    return Self.timedLines(units, within: source, turns: matches)
                }
                let text = Self.text(segment, start: start, end: end)
                guard !text.isEmpty else { return [] }
                return [GroupLine(source: source, text: text, speaker: Self.speaker(matches))]
            }
        }

        private static func speaker(_ matches: [SpeechTurn]) -> String? {
            guard let speaker = matches.first?.speaker,
                  matches.allSatisfy({ !$0.overlap && $0.speaker == speaker }) else { return nil }
            return speaker
        }

        private static func timedLines(_ units: [TimedText], within range: SourceRange,
                                       turns: [SpeechTurn]) -> [GroupLine] {
            var lines: [GroupLine] = []
            for unit in units {
                // A word straddling a group boundary belongs to exactly one side.
                let midpoint = unit.start + (unit.end - unit.start) / 2
                guard midpoint >= range.start, midpoint < range.end else { continue }
                var start = max(range.start, unit.start)
                var end = min(range.end, unit.end)
                let speaker = speaker(turns.filter { $0.source.start < end && $0.source.end > start })
                var text = unit.text
                // Match the recognizer's one-second limit between adjacent words.
                if let last = lines.last, last.speaker == speaker, start - last.source.end < 1 {
                    lines.removeLast()
                    start = last.source.start
                    end = max(last.source.end, end)
                    text = last.text + text
                }
                let source = SourceRange(recordingID: range.recordingID, runID: range.runID,
                                         start: start, end: end)
                lines.append(GroupLine(source: source, text: text, speaker: speaker))
            }
            return lines.compactMap { line in
                let text = line.text.trimmingCharacters(in: .whitespacesAndNewlines)
                return text.isEmpty ? nil : GroupLine(source: line.source, text: text, speaker: line.speaker)
            }
        }

        private static func text(_ segment: Segment, start: Double, end: Double) -> String {
            if start == segment.start && end == segment.end { return segment.text }
            // Older transcripts have only segment timestamps. Approximate a cut at a
            // word boundary, assigning each word once even when several cuts intersect.
            let words = segment.text.split(whereSeparator: \.isWhitespace)
            func index(_ time: Double) -> Int {
                let fraction = (time - segment.start) / (segment.end - segment.start)
                return Int((fraction * Double(words.count)).rounded())
            }
            return words[index(start)..<index(end)].joined(separator: " ")
        }
    }

    private struct Turn {
        let start: Double
        let end: Double
        let date: Date?
        let speaker: String?
        var duration: Double { end - start }
        var endDate: Date? { date?.addingTimeInterval(duration) }
    }

    private struct Result {
        var clips: [Clip] = []
        var completed: [GroupDraft] = []
        private struct Stretch {
            let position: RingPosition?
            let content: CurrentStretch
        }
        private var stretches: [Stretch] = []
        var current: [CurrentStretch] { stretches.map(\.content) }
        var covered = false
        private var start = 0.0
        private var last: Turn?
        private var durations: [String: Double] = [:]
        private var unknown = 0.0
        private var dialogue = false
        private var dialogueStart: Double?
        private var participants: Set<String> = []
        private struct Candidate {
            let turn: Turn
            let speech: Double
            let afterSolo: Bool
            let afterPause: Bool
        }
        private var exchange: [Candidate] = []

        private var kind: GroupKind? {
            if dialogue { return .conversation }
            let credible = durations.values.filter { $0 >= credibleSpeech }
            return credible.count == 1 && unknown < credibleSpeech ? .monologue : nil
        }

        private var idle: Double { dialogue ? dialogueIdle : soloIdle }

        var deadline: Date? {
            guard let clip = clips.last, clip.end > start else { return nil }
            let anchor = last == nil ? clip.endDate : last?.endDate
            return anchor?.addingTimeInterval(idle)
        }

        func inactive(at check: CaptureCheck) -> Bool {
            if let deadline { return check.time >= deadline }
            guard let observed = check.idleSeconds else { return false }
            return observed.isFinite && observed >= idle
        }

        mutating func forgetClock() {
            guard let last else { return }
            self.last = Turn(start: last.start, end: last.end, date: nil, speaker: last.speaker)
        }

        mutating func pause(until date: Date?, at offset: Double, resumed: Bool) {
            guard let last else { return }
            let gap = date.flatMap { time in last.endDate.map { time.timeIntervalSince($0) } }
                ?? offset - last.end
            let sustained = dialogueStart.map { last.end - $0 >= sustainedDialogue } ?? false
            let threshold = resumed && dialogue ? (sustained ? sustainedBreak : dialogueBreak) : idle
            guard gap >= threshold else { return }
            close(until: offset, reason: "Capture pause")
        }

        mutating func add(_ turn: Turn) {
            let pause = last.map { previous in
                turn.date.flatMap { date in previous.endDate.map { date.timeIntervalSince($0) } }
                    ?? turn.start - previous.end
            }
            last = turn
            guard let speaker = turn.speaker else {
                unknown += turn.duration
                if dialogue { continueDialogue() }
                return
            }
            let afterSolo = kind == .monologue
            durations[speaker, default: 0] += turn.duration
            let afterPause = (pause ?? 0) >= credibleSpeech
            if dialogue, participants.contains(speaker) || (exchange.isEmpty && !afterPause) {
                participants.insert(speaker)
                continueDialogue()
                return
            }
            var candidate = Candidate(turn: turn, speech: turn.duration, afterSolo: afterSolo, afterPause: afterPause)
            if let previous = exchange.last, previous.turn.speaker == speaker {
                // A long pause within a solo stretch separates earlier notes from the
                // opening question. Adjacent pieces of the same utterance stay together.
                let elapsed = turn.date.flatMap { date in previous.turn.endDate.map { date.timeIntervalSince($0) } }
                    ?? (turn.start - previous.turn.end)
                if elapsed < credibleSpeech {
                    let joined = Turn(start: previous.turn.start, end: turn.end,
                                      date: previous.turn.date, speaker: speaker)
                    candidate = Candidate(turn: joined, speech: previous.speech + turn.duration,
                                          afterSolo: previous.afterSolo, afterPause: previous.afterPause)
                }
                exchange.removeLast()
            }
            exchange.append(candidate)
            if exchange.count > 3 { exchange.removeFirst() }
            guard exchange.count == 3, exchange[0].turn.speaker == speaker,
                  exchange[0].speech + candidate.speech >= credibleSpeech,
                  exchange[1].speech >= credibleSpeech else { return }
            let first = exchange[0]
            if dialogue {
                guard first.afterPause else { return }
                archive(.conversation, until: first.turn.start, reason: "Different exchange")
                dialogueStart = first.turn.start
                participants = [speaker]
                if let other = exchange[1].turn.speaker { participants.insert(other) }
            } else {
                if let opening = openingAfterSolo(), opening > start {
                    archive(.monologue, until: opening, reason: "Exchange started")
                }
                participants = Set(exchange.compactMap { $0.turn.speaker })
                dialogue = true
                dialogueStart = first.turn.start
            }
            exchange.removeAll()
        }

        private mutating func continueDialogue() {
            participants.formUnion(exchange.compactMap { $0.turn.speaker })
            exchange.removeAll()
        }

        // Punctuation can refine an already verified exchange. It cannot
        // supply speech, a speaker, or an exchange on its own.
        private func openingAfterSolo() -> Double? {
            let first = exchange[0]
            if first.afterSolo { return first.turn.start }
            if let question = questionStart(in: first.turn) {
                let earlier = first.speech - (first.turn.end - question)
                return earlier >= credibleSpeech ? question : nil
            }
            let reply = exchange[1]
            if reply.afterSolo, exchange[2].speech >= credibleSpeech, questionStart(in: reply.turn) != nil {
                return reply.turn.start
            }
            return nil
        }

        private func questionStart(in turn: Turn) -> Double? {
            var start: Double?
            var question: Double?
            for clip in clips {
                guard let range = clip.slice(turn.start..<turn.end), let run = clip.run else { continue }
                for segment in run.segments {
                    for unit in segment.units ?? [] where unit.start >= range.start && unit.start < range.end {
                        let text = unit.text.trimmingCharacters(in: .whitespacesAndNewlines)
                        guard let last = text.last else { continue }
                        if start == nil { start = clip.offset + (unit.start - clip.span.source.start) }
                        question = last == "?" ? start : nil
                        if ".!?".contains(last) { start = nil }
                    }
                }
            }
            return question
        }

        mutating func close(until end: Double, reason: String) {
            archive(kind, until: end, reason: reason)
            reset(at: end)
        }

        mutating func keepCurrent(until end: Double) {
            let content = slice(until: end)
            // Keep open audio playable after review, even if it has no words.
            // A confirmed boundary still removes it from Current.
            if !content.ranges.isEmpty {
                let stretch = CurrentStretch(kind: kind, ranges: content.ranges, lines: named(content.lines))
                stretches.append(Stretch(position: clips.last?.span.position, content: stretch))
            }
            reset(at: end)
        }

        private mutating func archive(_ kind: GroupKind?, until end: Double, reason: String) {
            let content = slice(until: end)
            if let kind, !content.lines.isEmpty {
                completed.append(GroupDraft(kind: kind, ranges: playbackRanges(content),
                                            evidence: reason, segments: named(content.lines)))
            }
            // A confirmed boundary ends Current on this stream. Earlier interrupted
            // stretches remain in Recordings, including when their clocks are unknown.
            // The saved-audio offset retains the exact suffix of a split clip.
            if let position = clips.last(where: { $0.offset < end })?.span.position {
                stretches.removeAll { stretch in
                    guard let head = stretch.position else { return false }
                    return head.device == position.device && head.ring == position.ring && head.next < position.next
                }
            }
            start = end
        }

        // Preserve context around spoken lines without including hours of
        // unrelated leading or trailing noise in the completed playback.
        private func playbackRanges(_ content: (ranges: [SourceRange], lines: [GroupLine])) -> [SourceRange] {
            var ranges = content.ranges
            let first = content.lines[0].source
            let last = content.lines[content.lines.count - 1].source
            func contains(_ range: SourceRange, _ line: SourceRange) -> Bool {
                range.recordingID == line.recordingID && range.runID == line.runID &&
                    range.start <= line.start && line.end <= range.end
            }
            guard let lower = ranges.firstIndex(where: { contains($0, first) }),
                  let upper = ranges.lastIndex(where: { contains($0, last) }), lower <= upper
            else { return ranges }
            ranges = Array(ranges[lower...upper])
            let opening = ranges[0]
            let firstWord = content.lines.map(\.source).filter { contains(opening, $0) }.map(\.start).min() ?? first.start
            if firstWord - opening.start > dialogueBreak {
                ranges[0] = SourceRange(recordingID: opening.recordingID, runID: opening.runID,
                                        start: firstWord - 1, end: opening.end)
            }
            let closing = ranges[ranges.count - 1]
            let lastWord = content.lines.map(\.source).filter { contains(closing, $0) }.map(\.end).max() ?? last.end
            if closing.end - lastWord > dialogueBreak {
                ranges[ranges.count - 1] = SourceRange(recordingID: closing.recordingID, runID: closing.runID,
                                                        start: closing.start, end: lastWord + 1)
            }
            return ranges
        }

        private mutating func reset(at end: Double) {
            start = end
            last = nil
            durations.removeAll()
            unknown = 0
            dialogue = false
            dialogueStart = nil
            participants.removeAll()
            exchange.removeAll()
            clips.removeAll { $0.end <= end }
        }

        private func slice(until end: Double) -> (ranges: [SourceRange], lines: [GroupLine]) {
            var ranges: [SourceRange] = []
            var lines: [GroupLine] = []
            guard end > start else { return (ranges, lines) }
            for clip in clips {
                guard let range = clip.slice(start..<end) else { continue }
                // Timestamp jitter or a short pause within one recording can
                // bisect a single ASR line. Keep the original text and seek
                // interval when the cut is internal to the same group.
                if let last = ranges.last, last.recordingID == range.recordingID,
                   last.runID == range.runID, last.end == range.start,
                   clip.span.continuity == .contiguous || clip.span.continuity == .pause,
                   let run = clip.run, run.segments.contains(where: {
                       $0.start < range.start && range.start < $0.end
                   }) {
                    let merged = SourceRange(recordingID: range.recordingID, runID: range.runID,
                                             start: last.start, end: range.end)
                    ranges[ranges.count - 1] = merged
                    while let line = lines.last, line.source.recordingID == last.recordingID,
                          line.source.start >= last.start {
                        lines.removeLast()
                    }
                    lines += clip.lines(in: merged)
                    continue
                }
                ranges.append(range)
                lines += clip.lines(in: range)
            }
            return (ranges, lines)
        }
    }
}
