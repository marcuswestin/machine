import Foundation
import XCTest
@testable import BenchCore

final class BoundaryTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)
    private let device = UUID()

    private struct Clip {
        let item: Conversation
        let span: TimelineSpan
        let turns: [SpeechTurn]
        var source: SourceRange { span.source }

        func check(_ time: Date, muted: Bool = false, idle: Double? = nil) -> CaptureCheck {
            CaptureCheck(position: span.position!, time: time, muted: muted, idleSeconds: idle)
        }
    }

    private func clip(_ position: UInt64, at time: Double? = 0, duration: Double = 20,
                      continuity: Continuity = .start, text: String = "Note",
                      failure: String? = nil, pending: Bool = false, units: [TimedText]? = nil,
                      device: UUID? = nil, ring: UInt64 = 1, unsequenced: Bool = false,
                      turns: [(Double, Double, String?)] = []) -> Clip {
        let recording = Recording(id: UUID(), created: origin, source: "Fixture", duration: duration)
        var segment = Segment(start: 0, end: duration, speaker: "Fox", text: text)
        segment.units = units
        let run = Transcript(recording: recording, engine: "Fixture", version: "1", elapsed: 1,
                             segments: [segment], failure: failure)
        let item = Conversation(clip: recording, date: origin, runs: pending ? [] : [run], insights: nil)
        func range(_ start: Double, _ end: Double) -> SourceRange {
            SourceRange(recordingID: recording.id, runID: item.run?.id, start: start, end: end)
        }
        let head = RingPosition(device: device ?? self.device, ring: ring, next: position, dropped: 0)
        let span = TimelineSpan(source: range(0, duration), date: time.map { origin.addingTimeInterval($0) },
                                position: unsequenced ? nil : head, continuity: continuity)
        return Clip(item: item, span: span, turns: turns.map {
            SpeechTurn(source: range($0.0, $0.1), speaker: $0.2, overlap: false)
        })
    }

    private func group(_ clips: [Clip], checks: [CaptureCheck] = [], covered: [SourceRange]? = nil) -> Grouping {
        let evidence = SpeakerEvidence(turns: clips.flatMap(\.turns), covered: covered ?? clips.map(\.source))
        return BoundaryDetector.evaluate(clips.map(\.span), items: clips.reversed().map(\.item),
                                         evidence: evidence, checks: checks, now: origin.addingTimeInterval(10_000))
    }

    func testSoloInterruptedByDialogueAndLaterSolo() {
        let first = clip(1, text: "First thought", turns: [(0, 4, "A")])
        let second = clip(2, at: 200, duration: 40, continuity: .pause,
                          text: "Another thought What time Tomorrow Thanks New topic Long answer Today",
                          turns: [(0, 4, "A"), (8, 12, "A"), (12, 16, "B"), (16, 20, "A"),
                                  (20, 24, "B"), (24, 40, "A")])
        let third = clip(3, at: 360, continuity: .pause, text: "Last thought", turns: [(0, 4, "A")])
        let result = group([first, second, third])
        XCTAssertEqual(result.completed.map(\.kind), [.monologue, .conversation])
        XCTAssertEqual(result.completed.first?.ranges.map(\.end), [20, 8])
        XCTAssertEqual(result.completed.last?.ranges.map(\.start), [8])
        XCTAssertEqual(result.current, [third.source])
        let lines = result.completed.flatMap(\.segments) + result.lines
        XCTAssertEqual(lines.map(\.text).joined(separator: " "),
                       [first, second, third].map { $0.item.run!.segments[0].text }.joined(separator: " "))
        XCTAssertEqual(group([first, second, third], checks: [third.check(origin.addingTimeInterval(400), muted: true)])
            .completed.map(\.kind), [.monologue, .conversation, .monologue])
    }

    func testTimedWordsFollowSpeechRatherThanProportionalTextLength() {
        let units = [
            TimedText(start: 0, end: 1, text: "Camera"),
            TimedText(start: 6, end: 8, text: " Ready?"),
            TimedText(start: 9, end: 11, text: " Yes."),
            TimedText(start: 12, end: 14, text: " Great.")
        ]
        let item = clip(1, text: "Camera Ready? Yes. Great.", units: units,
                        turns: [(0, 3, "A"), (6, 8, "A"), (9, 11, "B"), (12, 14, "A")])
        let result = group([item], checks: [item.check(origin.addingTimeInterval(40), muted: true)])
        XCTAssertEqual(result.completed.map(\.kind), [.monologue, .conversation])
        let lines = result.completed.flatMap(\.segments)
        XCTAssertEqual(lines.map(\.text), ["Camera", "Ready?", "Yes.", "Great."])
        XCTAssertEqual(lines.map(\.speaker), ["Speaker 1", "Speaker 1", "Speaker 2", "Speaker 1"])
        XCTAssertEqual(lines.map(\.source.start), [0, 6, 9, 12])
        XCTAssertEqual(lines.map(\.source.end), [1, 8, 11, 14])
    }

    func testOneVoiceAcrossPausesStaysOneVoice() {
        let units = [
            TimedText(start: 25.59, end: 27.13, text: "First."),
            TimedText(start: 30.71, end: 32.85, text: " Ready?"),
            TimedText(start: 33.43, end: 35.13, text: " Yes."),
            TimedText(start: 36.03, end: 37.74, text: " Good.")
        ]
        let item = clip(1, duration: 39, text: "First. Ready? Yes. Good.", units: units,
                        turns: units.map { ($0.start, $0.end, "A") })
        let result = group([item], checks: [item.check(origin.addingTimeInterval(40), muted: true)])
        XCTAssertEqual(result.completed.map(\.kind), [.monologue])
        let lines = result.completed.flatMap(\.segments)
        XCTAssertEqual(lines.map(\.text), ["First.", "Ready? Yes. Good."])
        XCTAssertEqual(lines.map(\.speaker), ["Speaker 1", "Speaker 1"])
    }

    func testQuestionAfterStatementStaysWithReplyWithoutAPause() {
        let units = [
            TimedText(start: 0, end: 3, text: "All set."),
            TimedText(start: 3, end: 4, text: " Are"),
            TimedText(start: 4, end: 5, text: " you ready?"),
            TimedText(start: 5, end: 7, text: " Almost."),
            TimedText(start: 7, end: 8, text: " Fine.")
        ]
        let item = clip(1, text: "All set. Are you ready? Almost. Fine.", units: units,
                        turns: [(0, 5, "A"), (5, 7, "B"), (7, 8, "A")])
        let result = group([item], checks: [item.check(origin.addingTimeInterval(40), muted: true)])
        XCTAssertEqual(result.completed.map(\.kind), [.monologue, .conversation])
        XCTAssertEqual(result.completed.last?.ranges.map(\.start), [3])
        XCTAssertEqual(result.completed.flatMap(\.segments).map(\.text),
                       ["All set.", "Are you ready?", "Almost.", "Fine."])
    }

    func testInterruptionStartsWithQuestionFromSecondSpeaker() {
        let units = [
            TimedText(start: 0, end: 4, text: "My notes"),
            TimedText(start: 4, end: 6, text: " Ready?"),
            TimedText(start: 6, end: 9, text: " Yes, I am.")
        ]
        let item = clip(1, text: "My notes Ready? Yes, I am.", units: units,
                        turns: [(0, 4, "A"), (4, 6, "B"), (6, 9, "A")])
        let result = group([item], checks: [item.check(origin.addingTimeInterval(40), muted: true)])
        XCTAssertEqual(result.completed.map(\.kind), [.monologue, .conversation])
        XCTAssertEqual(result.completed.last?.ranges.map(\.start), [4])
        XCTAssertEqual(result.completed.last?.segments.map(\.text), ["Ready?", "Yes, I am."])
    }

    func testUnvoicedAndAmbiguousUnitsRemainUnassigned() {
        let units = [
            TimedText(start: 0, end: 1, text: " One"),
            TimedText(start: 1, end: 3, text: " ambiguous"),
            TimedText(start: 3, end: 4, text: " two"),
            TimedText(start: 4, end: 5, text: " gap")
        ]
        let item = clip(1, text: "One ambiguous two gap", units: units,
                        turns: [(0, 2, "A"), (2, 4, "B")])
        let lines = group([item]).lines
        XCTAssertEqual(lines.map(\.text), ["One", "ambiguous", "two", "gap"])
        XCTAssertEqual(lines.map(\.speaker), ["Speaker 1", nil, "Speaker 2", nil])
    }

    func testDifferentExchangeNeedsPauseAndSustainedEvidence() {
        let first = clip(1, turns: [(0, 3, "A"), (3, 6, "B"), (6, 9, "A")])
        let second = clip(2, at: 30, continuity: .pause,
                          turns: [(0, 2, "C"), (2, 5, "D"), (5, 7, "C")])
        let result = group([first, second])
        XCTAssertEqual(result.completed.map(\.kind), [.conversation])
        XCTAssertEqual(result.completed.first?.ranges, [first.source])
        XCTAssertEqual(result.current, [second.source])
        XCTAssertEqual(result.deadline, origin.addingTimeInterval(157))
        for turns in [[(0.0, 2.0, "C"), (2, 3, "D"), (3, 6, "C")],
                      [(0.0, 2.0, "A"), (2, 5, "D"), (5, 7, "A")]] {
            let next = clip(2, at: 30, continuity: .pause, turns: turns)
            XCTAssertTrue(group([first, next]).completed.isEmpty)
        }
        let adjacent = clip(1, turns: [(0, 3, "A"), (3, 6, "B"), (6, 9, "A"),
                                        (9, 11, "C"), (11, 14, "D"), (14, 16, "C")])
        XCTAssertTrue(group([adjacent]).completed.isEmpty)
    }

    func testUncoveredAudioStaysVisibleUntilLaterGroupCloses() {
        let first = clip(1, turns: [(0, 4, "A")])
        let pending = clip(2, at: 900, continuity: .pause, pending: true, turns: [(0, 4, "B")])
        let last = clip(3, at: 920, continuity: .contiguous, turns: [(0, 4, "A")])
        let active = group([first, pending, last])
        XCTAssertTrue(active.completed.isEmpty)
        XCTAssertEqual(active.current, [first.source, pending.source, last.source])
        let result = group([first, pending, last], checks: [last.check(origin.addingTimeInterval(950), muted: true)])
        XCTAssertEqual(result.completed.map(\.kind), [.monologue])
        XCTAssertEqual(result.completed.first?.ranges, [last.source])
        XCTAssertTrue(result.current.isEmpty)
        XCTAssertTrue(result.lines.isEmpty)
    }

    func testEarlierUnreviewedRecordingDoesNotReopenAfterConfirmedMute() {
        let old = clip(1, pending: true)
        let fresh = clip(2, at: 900, continuity: .gap, turns: [(0, 4, "A")])
        let result = group([old, fresh], checks: [fresh.check(origin.addingTimeInterval(930), muted: true)])
        XCTAssertEqual(result.completed.first?.ranges, [fresh.source])
        XCTAssertTrue(result.current.isEmpty)
        XCTAssertEqual(group([old, fresh]).current, [old.source, fresh.source])
    }

    func testMuteRetiresInterruptedStretchAndKeepsNewPendingAudio() {
        let stale = clip(1, pending: true)
        let note = clip(2, at: 900, continuity: .pause, turns: [(0, 4, "A")])
        let pending = clip(3, at: 920, duration: 700, continuity: .contiguous, pending: true)
        let tail = clip(4, at: 1620, continuity: .contiguous, turns: [(0, 4, "A")])
        let mute = tail.check(origin.addingTimeInterval(1650), muted: true)
        let next = clip(5, at: 1640, continuity: .contiguous, pending: true)
        let result = group([stale, note, pending, tail, next], checks: [mute])
        XCTAssertEqual(result.completed.first?.ranges, [tail.source])
        XCTAssertEqual(result.current, [next.source])
        XCTAssertTrue(result.lines.isEmpty)
    }

    func testExchangeRetiresEarlierReviewAndKeepsExactCurrentSuffix() {
        let old = clip(1, at: nil, pending: true)
        let item = clip(2, at: nil, continuity: .contiguous, text: "Notes Ready? Yes. Great.",
                        units: [TimedText(start: 0, end: 3, text: "Notes"),
                                TimedText(start: 6, end: 8, text: " Ready?"),
                                TimedText(start: 9, end: 11, text: " Yes."),
                                TimedText(start: 12, end: 14, text: " Great.")],
                        turns: [(0, 3, "A"), (6, 8, "A"), (9, 11, "B"), (12, 14, "A")])
        let pending = clip(3, at: nil, continuity: .contiguous, pending: true)
        let result = group([old, item, pending])
        XCTAssertEqual(result.completed.map(\.kind), [.monologue])
        XCTAssertEqual(result.completed.first?.ranges.first?.end, 6)
        let suffix = SourceRange(recordingID: item.item.id, runID: item.item.run?.id, start: 6, end: 20)
        XCTAssertEqual(result.current, [suffix, pending.source])
        XCTAssertEqual(result.lines.map(\.text), ["Ready?", "Yes.", "Great."])
    }

    func testLateAudioIsReplayedWithoutReopeningCurrent() {
        let first = clip(1, at: nil, turns: [(0, 4, "A")])
        let late = clip(2, at: nil, continuity: .contiguous, turns: [(0, 4, "B")])
        let gap = clip(3, at: nil, continuity: .gap, turns: [(0, 4, "A")])
        let last = clip(3, at: nil, continuity: .contiguous, turns: [(0, 4, "A")])
        let mute = last.check(origin.addingTimeInterval(100), muted: true)
        let before = group([first, gap], checks: [mute])
        XCTAssertEqual(before.completed.first?.ranges, [gap.source])
        XCTAssertTrue(before.current.isEmpty)
        let replay = group([first, late, last], checks: [mute])
        XCTAssertEqual(replay.completed.map(\.kind), [.conversation])
        XCTAssertEqual(replay.completed.first?.ranges, [first.source, late.source, last.source])
        XCTAssertTrue(replay.current.isEmpty)
        XCTAssertTrue(replay.lines.isEmpty)
    }

    func testClosureOnlyRetiresRowsOnTheSameDeviceAndRing() {
        let old = clip(1, at: nil, pending: true)
        let otherDevice = clip(1, at: nil, text: "Other device", device: UUID(), turns: [(0, 4, "B")])
        let otherRing = clip(1, at: nil, pending: true, ring: 2)
        let file = clip(1, at: nil, continuity: .uncertain, text: "File", unsequenced: true)
        let last = clip(2, at: nil, continuity: .uncertain, turns: [(0, 4, "A")])
        let mute = last.check(origin.addingTimeInterval(100), muted: true)
        let result = group([old, otherDevice, otherRing, file, last], checks: [mute])
        XCTAssertEqual(result.completed.first?.ranges, [last.source])
        XCTAssertEqual(result.current, [otherDevice.source, otherRing.source, file.source])
        XCTAssertEqual(result.lines.map(\.text), ["Other device", "File"])
    }

    func testUnverifiedMuteCannotRetireEarlierRows() {
        let pending = clip(1, pending: true)
        let last = clip(2, at: 20, continuity: .contiguous, turns: [(0, 4, "A")])
        let conflict = clip(2, at: nil, continuity: .overlap, turns: [(0, 4, "B")])
        let mute = last.check(origin.addingTimeInterval(50), muted: true)
        let stale = last.check(origin.addingTimeInterval(39), muted: true)
        let future = last.check(origin.addingTimeInterval(20_000), muted: true)
        let wrongHead = clip(3).check(origin.addingTimeInterval(100), muted: true)
        for check in [stale, future, wrongHead] {
            let result = group([pending, last], checks: [check])
            XCTAssertTrue(result.completed.isEmpty)
            XCTAssertEqual(result.current, [pending.source, last.source])
        }
        let ambiguous = group([pending, last, conflict], checks: [mute])
        XCTAssertTrue(ambiguous.completed.isEmpty)
        XCTAssertEqual(ambiguous.current, [pending.source, last.source, conflict.source])
    }

    func testFailedTranscriptionWithNoTurnsCannotVerifySilence() {
        let note = clip(1, turns: [(0, 4, "A")])
        let failed = clip(2, at: 20, continuity: .contiguous, failure: "Failed")
        let mute = failed.check(origin.addingTimeInterval(50), muted: true)
        let result = group([note, failed], checks: [mute])
        XCTAssertTrue(result.completed.isEmpty)
        XCTAssertEqual(result.current, [note.source, failed.source])
        XCTAssertEqual(result.lines.map(\.text), ["Note"])
    }

    func testSpuriousActivityInReviewedNoSpeechDoesNotKeepConversationOpen() {
        let first = clip(1, turns: [(0, 3, "A"), (3, 6, "B"), (6, 9, "A")])
        let noisy = clip(2, at: 20, duration: 180, continuity: .contiguous,
                         failure: "No speech was recognized.", turns: [(0, 180, "B")])
        let next = clip(3, at: 200, continuity: .contiguous, turns: [(0, 4, "A")])
        let result = group([first, noisy, next])
        XCTAssertEqual(result.completed.map(\.kind), [.conversation])
        XCTAssertEqual(result.completed.first?.segments.map(\.text), ["Note"])
        XCTAssertEqual(result.completed.first?.ranges, [first.source])
        XCTAssertEqual(result.current, [next.source])
        XCTAssertEqual(result.deadline, origin.addingTimeInterval(804))
        let waiting = group([first, noisy])
        XCTAssertEqual(waiting.completed.first?.ranges, [first.source])
        XCTAssertTrue(waiting.current.isEmpty)
        XCTAssertNil(waiting.deadline)
    }

    func testMissedShortReplyKeepsItsWordsAndDoesNotInventAnotherSpeaker() {
        let units = [TimedText(start: 0, end: 4, text: "Start."),
                     TimedText(start: 10, end: 10.5, text: " Yes."),
                     TimedText(start: 15, end: 18, text: " Done.")]
        let item = clip(1, text: "Start. Yes. Done.", units: units, turns: [(0, 4, "A"), (15, 18, "A")])
        let result = group([item], checks: [item.check(origin.addingTimeInterval(30), muted: true)])
        XCTAssertEqual(result.completed.map(\.kind), [.monologue])
        XCTAssertEqual(result.completed.first?.segments.map(\.text), ["Start.", "Yes.", "Done."])
        XCTAssertEqual(result.completed.first?.segments.map(\.speaker), ["Speaker 1", nil, "Speaker 1"])
    }

    func testRecurringSpeakersSeparateAtNaturalPauseWithoutWaitingForMute() {
        let turns: [(Double, Double, String?)] = [(0, 3, "A"), (3, 6, "B"), (6, 9, "A")]
        let first = clip(1, turns: turns)
        let next = clip(2, at: 40, continuity: .pause, turns: turns)
        let result = group([first, next])
        XCTAssertEqual(result.completed.map(\.kind), [.conversation])
        XCTAssertEqual(result.completed.first?.ranges, [first.source])
        XCTAssertEqual(result.stretches.map(\.kind), [.conversation])
        XCTAssertEqual(result.current, [next.source])
        XCTAssertEqual(result.deadline, origin.addingTimeInterval(169))
    }

    func testSustainedExchangeNeedsNaturalPauseRatherThanElapsedTimeAlone() {
        let turns: [(Double, Double, String?)] = [(0, 3, "A"), (3, 6, "B"), (6, 310, "A")]
        let first = clip(1, duration: 310, turns: turns)
        let uninterrupted = clip(2, at: 310, continuity: .contiguous, turns: [(0, 8, "B"), (8, 13, "A")])
        let continuous = group([first, uninterrupted])
        XCTAssertTrue(continuous.completed.isEmpty)
        XCTAssertEqual(continuous.stretches.map(\.kind), [.conversation])
        let resumed = clip(2, at: 320, continuity: .pause, turns: [(0, 8, "A")])
        let split = group([first, resumed])
        XCTAssertEqual(split.completed.map(\.kind), [.conversation])
        XCTAssertEqual(split.stretches.map(\.kind), [.monologue])
        XCTAssertEqual(split.current, [resumed.source])
    }

    func testTimedSpeechSeparatesUnknownClockNoiseAndPreservesAllWords() {
        let units = [
            TimedText(start: 0, end: 3, text: "First"),
            TimedText(start: 3, end: 6, text: " Reply"),
            TimedText(start: 6, end: 9, text: " Done."),
            TimedText(start: 1800, end: 1804, text: " Later")
        ]
        let item = clip(1, at: nil, duration: 3600, text: "First Reply Done. Later", units: units,
                        turns: [(0, 3, "A"), (3, 6, "B"), (6, 3600, "A")])
        let result = group([item], checks: [item.check(origin.addingTimeInterval(4000), muted: true)])
        XCTAssertEqual(result.completed.map(\.kind), [.conversation, .monologue])
        XCTAssertEqual(result.completed.flatMap(\.segments).map(\.text), ["First", "Reply", "Done.", "Later"])
        XCTAssertEqual(result.completed.first?.ranges.first?.end, 10)
        XCTAssertEqual(result.completed.last?.ranges.first?.start, 1799)
        XCTAssertEqual(result.completed.last?.ranges.first?.end, 1805)
        XCTAssertTrue(result.current.isEmpty)
    }

    func testCurrentKeepsDistinctSpeakerNamespacesAcrossPendingAudioAndGaps() {
        let first = clip(1, turns: [(0, 4, "A")])
        let pending = clip(2, at: 20, continuity: .contiguous, pending: true)
        let third = clip(3, at: 40, continuity: .contiguous, turns: [(0, 4, "B")])
        let fourth = clip(4, at: 60, continuity: .gap, turns: [(0, 3, "C"), (3, 6, "D"), (6, 9, "C")])
        let result = group([first, pending, third, fourth])
        XCTAssertEqual(result.stretches.map(\.kind), [.monologue, nil, .monologue, .conversation])
        XCTAssertEqual(result.stretches.map(\.id), [first.source, pending.source, third.source, fourth.source])
        XCTAssertEqual(result.stretches[2].lines.first?.speaker, "Speaker 1")
        XCTAssertEqual(result.current, [first.source, pending.source, third.source, fourth.source])
        XCTAssertEqual(result.lines.map(\.text), ["Note", "Note", "Note"])
    }

    func testUnverifiedClockJumpCannotForceAnInactivityBoundary() {
        let first = clip(1, turns: [(0, 4, "A")])
        let second = clip(2, at: 900, continuity: .contiguous, turns: [(0, 4, "A")])
        let result = group([first, second])
        XCTAssertTrue(result.completed.isEmpty)
        XCTAssertEqual(result.current, [first.source, second.source])
    }

    func testReplySplitAcrossContiguousClipsStillCompletesExchange() {
        let first = clip(1, duration: 4, turns: [(0, 1, "A"), (1, 3, "B"), (3, 4, "A")])
        let second = clip(2, at: 4, continuity: .contiguous, turns: [(0, 1, "A")])
        let result = group([first, second], checks: [second.check(origin.addingTimeInterval(125))])
        XCTAssertEqual(result.completed.map(\.kind), [.conversation])
        XCTAssertEqual(result.completed.first?.ranges, [first.source, second.source])
    }

    func testWordCrossingExchangeCutAppearsOnce() {
        let units = [
            TimedText(start: 1, end: 3, text: "Ready."),
            TimedText(start: 5, end: 7, text: " Now?"),
            TimedText(start: 8, end: 10, text: " Yes."),
            TimedText(start: 10, end: 12, text: " Good.")
        ]
        let item = clip(1, text: "Ready. Now? Yes. Good.", units: units,
                        turns: [(1, 3, "A"), (6, 8, "A"), (8, 10, "B"), (10, 12, "A")])
        let result = group([item], checks: [item.check(origin.addingTimeInterval(30), muted: true)])
        XCTAssertEqual(result.completed.map(\.kind), [.monologue, .conversation])
        XCTAssertEqual(result.completed.flatMap(\.segments).map(\.text), ["Ready.", "Now?", "Yes.", "Good."])
        XCTAssertEqual(result.completed.last?.segments.first?.source.start, 6)
    }

    func testPendingWithoutSpeechIsNotSilence() {
        let first = clip(1, turns: [(0, 4, "A")])
        let pending = clip(2, at: 20, duration: 700, continuity: .contiguous, pending: true)
        let result = group([first, pending], checks: [pending.check(origin.addingTimeInterval(1000), muted: true)])
        XCTAssertTrue(result.completed.isEmpty)
        XCTAssertEqual(result.current, [first.source, pending.source])
    }

    func testShortReplyCannotPromoteOneVoiceToDialogue() {
        let item = clip(1, turns: [(0, 4, "A"), (5, 6.7, "B"), (8, 12, "A")])
        let result = group([item], checks: [item.check(origin.addingTimeInterval(40), muted: true)])
        XCTAssertFalse(result.completed.contains { $0.kind == .conversation })
    }

    func testInternalPauseDoesNotDetachFirstWordOfOneLine() {
        let item = clip(2, text: "I need to pack my camera", turns: [(0, 1, "A"), (5, 10, "A")])
        let first = SourceRange(recordingID: item.item.id, runID: item.item.run?.id, start: 0, end: 2)
        let second = SourceRange(recordingID: item.item.id, runID: item.item.run?.id, start: 2, end: 20)
        let spans = [
            TimelineSpan(source: first, date: origin, position: clip(1).span.position, continuity: .start),
            TimelineSpan(source: second, date: origin.addingTimeInterval(5), position: item.span.position, continuity: .pause)
        ]
        let result = BoundaryDetector.evaluate(spans, items: [item.item],
            evidence: SpeakerEvidence(turns: item.turns, covered: [item.source]),
            checks: [item.check(origin.addingTimeInterval(40), muted: true)], now: origin.addingTimeInterval(50))
        XCTAssertEqual(result.completed.first?.segments.map(\.text), ["I need to pack my camera"])
        XCTAssertEqual(result.completed.first?.ranges, [item.source])
    }

    func testDialogueWaitsForFreshExactCheckAndReplaysAfterRestart() {
        let speech = clip(1, turns: [(0, 1, "A"), (1, 3, "B"), (3, 4, "A")])
        let deadline = origin.addingTimeInterval(124)
        let stale = speech.check(deadline.addingTimeInterval(-1))
        let other = clip(2).check(deadline)
        let future = speech.check(origin.addingTimeInterval(20_000))
        let result = group([speech], checks: [stale, other, future])
        XCTAssertEqual(result.current, [speech.source])
        XCTAssertEqual(result.deadline, deadline)
        XCTAssertEqual(result.completed, [])
        let fresh = speech.check(deadline)
        let replay = group([speech], checks: [fresh])
        XCTAssertEqual(replay.completed.map(\.kind), [.conversation])
        XCTAssertEqual(replay.completed, group([speech], checks: [fresh]).completed)
        XCTAssertNil(replay.deadline)
        XCTAssertTrue(replay.current.isEmpty)
    }

    func testUnsequencedImportsKeepThePendantDeadlineAndSurviveClosure() {
        let speech = clip(1, turns: [(0, 1, "A"), (1, 3, "B"), (3, 4, "A")])
        let file = clip(2, at: nil, continuity: .uncertain, text: "Imported", unsequenced: true)
        let deadline = origin.addingTimeInterval(124)
        let active = group([speech, file])
        XCTAssertEqual(active.deadline, deadline)
        XCTAssertEqual(active.current, [speech.source, file.source])
        let closed = group([speech, file], checks: [speech.check(deadline)])
        XCTAssertNil(closed.deadline)
        XCTAssertEqual(closed.completed.map(\.kind), [.conversation])
        XCTAssertEqual(closed.current, [file.source])
        XCTAssertEqual(closed.lines.map(\.text), ["Imported"])
    }

    func testLateAudioChangesTheBoundary() {
        let first = clip(1, turns: [(0, 4, "A")])
        let missing = clip(2, at: 20, continuity: .contiguous, turns: [(0, 4, "B")])
        let last = clip(3, at: 40, continuity: .contiguous, turns: [(0, 4, "A")])
        let check = last.check(origin.addingTimeInterval(200))
        let gap = clip(3, at: 40, continuity: .gap, turns: [(0, 4, "A")])
        XCTAssertTrue(group([first, gap], checks: [check]).completed.isEmpty)
        let replay = group([first, missing, last], checks: [check])
        XCTAssertEqual(replay.completed.map(\.kind), [.conversation])
        XCTAssertEqual(replay.completed.first?.ranges, [first.source, missing.source, last.source])
    }

    func testGapsOverlapAndUncertainClocksDoNotSupplySilence() {
        let first = clip(1, turns: [(0, 4, "A")])
        for continuity in [Continuity.gap, .overlap, .uncertain] {
            let next = clip(2, at: 900, continuity: continuity, turns: [(0, 4, "A")])
            XCTAssertEqual(group([first, next]).current, [first.source, next.source])
            let result = group([first, next], checks: [next.check(origin.addingTimeInterval(1600))])
            XCTAssertEqual(result.completed.first?.ranges, [next.source])
            XCTAssertTrue(result.current.isEmpty)
        }
    }

    func testUnclockedTailUsesObservedIdleOnly() {
        let first = clip(1, at: nil, continuity: .uncertain, turns: [(0, 4, "A")])
        let next = clip(2, at: nil, continuity: .contiguous, turns: [(0, 4, "A")])
        let now = origin.addingTimeInterval(1000)
        XCTAssertTrue(group([first, next], checks: [next.check(now)]).completed.isEmpty)
        XCTAssertTrue(group([first, next], checks: [next.check(now, idle: 599)]).completed.isEmpty)
        let result = group([first, next], checks: [next.check(now, idle: 600)])
        XCTAssertEqual(result.completed.first?.ranges, [first.source, next.source])
    }

    func testMissingEvidenceFailedAndPendingClipsDoNotCloseFromSilence() {
        let first = clip(1, turns: [(0, 4, "A")])
        let silent = clip(2, at: 20, duration: 700, continuity: .contiguous, failure: "No speech was recognized.")
        let failed = clip(2, at: 20, duration: 700, continuity: .contiguous,
                          failure: "Failed", turns: [(0, 8, "A")])
        let pending = clip(2, at: 20, duration: 700, continuity: .contiguous,
                           pending: true, turns: [(0, 8, "A")])
        let check = silent.check(origin.addingTimeInterval(1000))
        for next in [silent, failed, pending] {
            let result = group([first, next], checks: [check], covered: [first.source])
            XCTAssertTrue(result.completed.isEmpty)
            XCTAssertEqual(result.current, [first.source, next.source])
            XCTAssertEqual(result.deadline, origin.addingTimeInterval(1320))
        }
        XCTAssertTrue(group([first, failed], checks: [check]).completed.isEmpty)
        XCTAssertTrue(group([first, pending], checks: [check]).completed.isEmpty)
        XCTAssertEqual(group([first, silent], checks: [check]).completed.map(\.kind), [.monologue])
    }

    func testEarlierMuteLeavesUncoveredTailAndIndependentLabels() {
        let first = clip(1, turns: [(0, 4, "private label")])
        let next = clip(2, at: 20, continuity: .contiguous, turns: [(0, 4, "other label")])
        let mute = first.check(origin.addingTimeInterval(20), muted: true)
        let result = group([first, next], checks: [mute], covered: [first.source])
        XCTAssertEqual(result.completed.first?.segments.first?.speaker, "Speaker 1")
        XCTAssertEqual(result.current, [next.source])
        XCTAssertNil(result.lines.first?.speaker)
        XCTAssertEqual(group([first, next], checks: [mute]).lines.first?.speaker, "Speaker 1")
    }

    func testRegressedAndFutureClocksCannotCloseTheTail() {
        let first = clip(1, at: 1000, turns: [(0, 4, "A")])
        for time in [10.0, 20_000.0] {
            let second = clip(2, at: time, continuity: .contiguous, turns: [(0, 4, "B")])
            let result = group([first, second], checks: [second.check(origin.addingTimeInterval(3000))])
            XCTAssertTrue(result.completed.isEmpty)
            XCTAssertEqual(result.current, [first.source, second.source])
            XCTAssertNil(result.deadline)
        }
    }

    func testReviewedClipsWithoutWordsRemainPlayableUntilBoundary() {
        let first = clip(1, failure: "No speech was recognized.")
        let second = clip(2, at: 20, continuity: .contiguous, failure: "No speech was recognized.")
        let reviewed = group([first, second])
        XCTAssertEqual(reviewed.current, [first.source, second.source])
        XCTAssertTrue(reviewed.pendingReview.isEmpty)
        XCTAssertEqual(group([first, second], covered: [first.source]).pendingReview, [second.source])
        let mute = second.check(origin.addingTimeInterval(45), muted: true)
        let closed = group([first, second], checks: [mute])
        XCTAssertTrue(closed.current.isEmpty)
        XCTAssertTrue(closed.completed.isEmpty)
    }

    func testUnknownAndOverlappingSpeechStaysUnassigned() {
        let unknown = clip(1, turns: [(0, 4, nil)])
        let result = group([unknown])
        XCTAssertEqual(result.lines.map(\.text), ["Note"])
        XCTAssertNil(result.lines.first?.speaker)
        let expired = group([unknown], checks: [unknown.check(origin.addingTimeInterval(604))])
        XCTAssertTrue(expired.completed.isEmpty)
        XCTAssertTrue(expired.current.isEmpty)
        let simultaneous = clip(1, turns: [(0, 4, "A"), (1, 3, "B"), (3, 4, "A")])
        let muted = simultaneous.check(origin.addingTimeInterval(25), muted: true)
        XCTAssertTrue(group([simultaneous], checks: [muted]).completed.isEmpty)
        let brief = clip(1, turns: [(0, 4, "A"), (4, 4.5, "B"), (5, 10, "A")])
        XCTAssertEqual(group([brief], checks: [muted]).completed.map(\.kind), [.monologue])
    }

    func testNoIdentityInferredFromLocalLabelsOrTransferTime() {
        let first = clip(1, text: "Word", turns: [(0, 4, "A")])
        let second = clip(2, at: 20, continuity: .contiguous, turns: [(0, 4, "B")])
        let result = group([first, second], covered: [])
        XCTAssertEqual(result.current, [first.source, second.source])
        XCTAssertEqual(result.lines.map(\.text), ["Word", "Note"])
        XCTAssertTrue(result.lines.allSatisfy { $0.speaker == nil })
        XCTAssertTrue(result.completed.isEmpty)
    }

    func testRecognizedTextWithoutVoiceEvidenceCannotCloseAsSilence() {
        let first = clip(1, turns: [(0, 4, "A")])
        let missed = clip(2, at: 20, duration: 700, continuity: .contiguous, text: "Missed")
        let result = group([first, missed], checks: [missed.check(origin.addingTimeInterval(1000))])
        XCTAssertTrue(result.completed.isEmpty)
        XCTAssertEqual(result.lines.map(\.text), ["Note", "Missed"])
        XCTAssertEqual(result.current, [first.source, missed.source])
    }

    func testMuteWaitsForPendingReview() {
        let pending = clip(1, pending: true)
        let mute = pending.check(origin.addingTimeInterval(30), muted: true)
        let waiting = group([pending], checks: [mute], covered: [])
        XCTAssertEqual(waiting.current, [pending.source])
        XCTAssertTrue(waiting.completed.isEmpty)
        let ready = clip(1, turns: [(0, 5, "A")])
        let replay = group([ready], checks: [mute])
        XCTAssertEqual(replay.completed.map(\.kind), [.monologue])
        XCTAssertTrue(replay.current.isEmpty)
    }

    func testMuteBeforeCommitForcesReviewOnlyWhenItsHeadArrives() {
        let first = clip(1)
        let second = clip(2, at: 20, continuity: .contiguous, pending: true)
        let third = clip(3, at: 40, continuity: .contiguous)
        let checks = [first.check(origin.addingTimeInterval(20), muted: true),
                      second.check(origin.addingTimeInterval(40), muted: true)]
        let before = [first.span]
        let committed = before + [second.span]
        XCTAssertTrue(BoundaryDetector.reachedCheckpoint(committed, after: before, checks: checks))
        XCTAssertFalse(BoundaryDetector.reachedCheckpoint(committed, after: committed, checks: checks))
        XCTAssertFalse(BoundaryDetector.reachedCheckpoint(committed + [third.span], after: committed,
                                                          checks: checks))
    }

    func testInterruptionRequiresCredibleSoloBeforeExchange() {
        for earlier in ["C", nil] {
            let item = clip(1, turns: [(0, 4, "A"), (4, 8, earlier), (8, 10, "D"),
                                       (10, 12, "A"), (12, 16, "B"), (16, 20, "A")])
            let result = group([item], checks: [item.check(origin.addingTimeInterval(30), muted: true)])
            XCTAssertEqual(result.completed.map(\.kind), [.conversation])
            XCTAssertEqual(result.completed.first?.ranges, [item.source])
        }
    }

    func testUndatedSilenceInvalidatesEarlierInactivityClock() {
        let first = clip(1, turns: [(0, 4, "A")])
        let silent = clip(2, at: nil, continuity: .contiguous, failure: "No speech was recognized.")
        let check = silent.check(origin.addingTimeInterval(900), idle: 10)
        let result = group([first, silent], checks: [check])
        XCTAssertTrue(result.completed.isEmpty)
        XCTAssertNil(result.deadline)
        XCTAssertEqual(result.current, [first.source, silent.source])
    }
}
