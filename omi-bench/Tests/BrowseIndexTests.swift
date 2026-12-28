import Foundation
import XCTest
@testable import BenchCore

final class BrowseIndexTests: XCTestCase {
    private let origin = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ offset: Double, _ text: String, source: String = "Fixture") -> Conversation {
        let clip = Recording(id: UUID(), created: origin.addingTimeInterval(offset), source: source, duration: 10)
        let run = Transcript(recording: clip, engine: "Test", version: "1", elapsed: 1,
                             segments: [Segment(start: 2, end: 5, speaker: "A", text: text)])
        return Conversation(clip: clip, date: clip.created, runs: [run], insights: nil)
    }

    private func group(_ kind: GroupKind, _ items: [Conversation], insights: Insights? = nil) -> SavedGroup {
        let ranges = items.map { SourceRange(recordingID: $0.id, runID: $0.run?.id, start: 0, end: 10) }
        let lines = items.map { item in
            let source = SourceRange(recordingID: item.id, runID: item.run?.id, start: 2, end: 5)
            return GroupLine(source: source, text: item.preview, speaker: "Speaker 1")
        }
        let draft = GroupDraft(kind: kind, ranges: ranges, evidence: "Fixture", segments: lines)
        return SavedGroup(id: UUID(), revision: UUID(), draft: draft, insights: insights)
    }

    func testRecordingDaysUseLocalCaptureTimesAcrossMidnight() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: -5 * 3600)!
        let day = calendar.startOfDay(for: origin)
        let first = item(0, "One")
        let second = item(30, "Two")
        let third = item(60, "Three")
        let spans = [(first, -4.0), (second, 5.0), (third, 0.0)].map { clip, seconds in
            TimelineSpan(source: SourceRange(recordingID: clip.id, runID: clip.run?.id, start: 0, end: 10),
                         date: day.addingTimeInterval(seconds), position: nil, continuity: .start)
        }
        let index = BrowseIndex(items: [third, first, second], groups: [], spans: spans)
        let days = index.recordingDays(calendar: calendar)
        XCTAssertEqual(days.map(\.id), [day, calendar.date(byAdding: .day, value: -1, to: day)!])
        XCTAssertEqual(days.map { $0.recordings.map(\.id) }, [[second.id, third.id], [first.id]])
    }

    func testHistoryOrdersGroupsByCaptureAndKeepsUnsequencedRecordingsAccessible() {
        let first = item(60, "Group without moments", source: "Monologue")
        let second = item(0, "Dialogue")
        let pending = Recording(id: UUID(), created: origin, source: "Fixture", duration: 3)
        let unassigned = Conversation(clip: pending, date: pending.created, runs: [], insights: nil)
        let solo = group(.monologue, [first])
        let chat = group(.conversation, [second])
        let span = TimelineSpan(source: chat.draft.ranges[0], date: origin.addingTimeInterval(120),
                                position: nil, continuity: .start)
        let index = BrowseIndex(items: [first, second, unassigned], groups: [chat, solo], spans: [span])
        XCTAssertEqual(index.history(.all).map(\.title), ["Conversation", "Monologue"])
        XCTAssertEqual(index.history(.all).map(\.usesSavedDate), [false, true])
        XCTAssertEqual(index.history(.conversations).first?.messages.map(\.text), ["Dialogue"])
        XCTAssertEqual(index.history(.monologues).first?.messages.map(\.text), ["Group without moments"])
        XCTAssertEqual(index.history(.legacy).count, 3)
        XCTAssertTrue(index.search("  ", topic: nil).isEmpty)
        XCTAssertEqual(index.search("moments", topic: nil).map(\.id), ["group.\(solo.id).line.0"])
    }

    func testSearchUsesBoundedCrossClipMomentAndTopicFilter() throws {
        let first = item(0, "Meet at the bridge")
        let next = item(60, "Bring a camera")
        let other = item(120, "Bridge out")
        let event = Moment(title: "Cross the bridge", start: 9, end: 12)
        let insights = Insights(summary: "Go walking", topics: ["Travel"], events: [event])
        let chat = group(.conversation, [first, next], insights: insights)
        let index = BrowseIndex(items: [first, next, other], groups: [chat], spans: [])
        XCTAssertEqual(index.topics, ["Travel"])
        XCTAssertEqual(index.search("walking", topic: nil).map(\.title), ["Go walking"])
        XCTAssertEqual(index.search("travel", topic: nil).map(\.title), ["Travel · Go walking"])
        XCTAssertEqual(index.search("bridge", topic: nil).map(\.title),
                       ["Bridge out", "Cross the bridge", "Meet at the bridge"])
        let matches = index.search(" bridge ", topic: "Travel")
        XCTAssertEqual(matches.map(\.title), ["Cross the bridge", "Meet at the bridge"])
        let moment = try XCTUnwrap(matches.first)
        XCTAssertEqual(moment.ranges.map(\.start), [9, 0])
        XCTAssertEqual(moment.ranges.map(\.end), [10, 2])
        XCTAssertEqual(moment.focus, moment.ranges.first)
        XCTAssertEqual(moment.momentIndex, 0)
        XCTAssertEqual(moment.date, next.date)
        XCTAssertEqual(index.history(.all).first?.moments.first?.ranges, moment.ranges)
        XCTAssertEqual(matches.last?.focus, chat.draft.segments[0].source)
    }

    func testHistoryLimitsOpeningMessagesAndKeepsSeparateMoments() throws {
        let first = item(0, "Bring the camera")
        let next = item(60, "And a spare battery")
        let insights = Insights(summary: "Packing", topics: [], events: [
            Moment(title: "Camera", start: 2, end: 5),
            Moment(title: "Battery", start: 13, end: 15)
        ])
        let chat = group(.conversation, [first, next], insights: insights)
        let spans = [
            TimelineSpan(source: chat.draft.ranges[0], date: origin.addingTimeInterval(120),
                         position: nil, continuity: .start),
            TimelineSpan(source: chat.draft.ranges[1], date: origin.addingTimeInterval(180),
                         position: nil, continuity: .pause)
        ]
        let index = BrowseIndex(items: [first, next], groups: [chat], spans: spans)
        let row = try XCTUnwrap(index.history(.all).first)
        XCTAssertEqual(row.date, origin.addingTimeInterval(183))
        XCTAssertFalse(row.usesSavedDate)
        XCTAssertEqual(row.messages.map(\.text), ["Bring the camera", "And a spare battery"])
        XCTAssertEqual(row.messages.map { row.messageTimes[$0.source]?.date },
                       [origin.addingTimeInterval(122), origin.addingTimeInterval(182)])
        XCTAssertEqual(row.moments.map(\.momentIndex), [1, 0])
        XCTAssertEqual(row.moments.map(\.title), ["Battery", "Camera"])
        XCTAssertEqual(row.ranges, chat.draft.ranges)
        let preview = row.preview(includeMoments: true)
        XCTAssertEqual(preview.items.map(\.date), [122, 182].map(origin.addingTimeInterval))
        let clips = (0..<6).map { item(Double($0) * 10, "Line \($0)") }
        let long = BrowseIndex(items: clips, groups: [group(.conversation, clips)], spans: [])
        let opening = try XCTUnwrap(long.history(.all).first)
        XCTAssertEqual(opening.historyCount, 6)
        XCTAssertEqual(opening.messages.map(\.text), ["Line 0", "Line 1", "Line 2"])
        XCTAssertEqual(row.preview(includeMoments: false).items.count, 2)
        let match = try XCTUnwrap(index.search("battery camera", topic: nil).first)
        XCTAssertEqual(match.id, "group.\(chat.id).line.0")
        XCTAssertEqual(match.ranges, chat.draft.segments.map(\.source))
        XCTAssertEqual(match.focus, match.ranges.first)
        XCTAssertEqual(match.date, origin.addingTimeInterval(182))
    }

    func testPreviewInterleavesMomentsWithFourNewestMessagesAcrossClockChanges() throws {
        let source = item(0, "First")
        let parts = (0..<6).map { i in
            Segment(start: Double(i), end: Double(i + 1), speaker: i.isMultiple(of: 2) ? "A" : "B", text: "\(i)")
        }
        let run = Transcript(recording: source.clip, engine: "Test", version: "1", elapsed: 1, segments: parts)
        let insights = Insights(summary: "Talk", topics: [], events: [
            Moment(title: "Later capture", start: 1.5, end: 2),
            Moment(title: "Earlier capture", start: 4.5, end: 5)
        ])
        let item = Conversation(clip: source.clip, date: source.date, runs: [run], insights: insights)
        let spans = [
            TimelineSpan(source: SourceRange(recordingID: item.id, runID: run.id, start: 0, end: 3),
                         date: origin.addingTimeInterval(120), position: nil, continuity: .start),
            TimelineSpan(source: SourceRange(recordingID: item.id, runID: run.id, start: 3, end: 10),
                         date: origin, position: nil, continuity: .uncertain)
        ]
        let index = BrowseIndex(items: [item], groups: [], spans: spans)
        let row = try XCTUnwrap(index.history(.legacy).first)
        let preview = row.preview(includeMoments: true)
        XCTAssertEqual(preview.items.map(\.date), [122, 121.5, 121, 120, 2, 1.5].map(origin.addingTimeInterval))
        XCTAssertEqual(preview.hiddenMessages, 2)
        guard case .moment(let moment) = preview.items[1] else { return XCTFail("Expected interleaved moment") }
        XCTAssertEqual(moment.ranges.first?.start, 1.5)
        XCTAssertEqual(moment.focus, moment.ranges.first)
        let thread = MessageThread(run: run)
        let messages = index.preview(thread)
        XCTAssertEqual(messages.items.map(\.date), [122, 121, 120, 2].map(origin.addingTimeInterval))
        XCTAssertEqual(messages.latestMessage?.text, "2")
        XCTAssertEqual(index.recordingTimestamp(for: item).date, messages.items.first?.date)
        XCTAssertEqual(thread.messages.map(\.source.start), [0, 1, 2, 3, 4, 5])
    }

    func testSingleSpeakerPreviewUsesLatestRecognizedLineAndKeepsPendingAndFailureText() throws {
        let source = item(0, "First")
        let run = Transcript(recording: source.clip, engine: "Test", version: "1", elapsed: 1, segments: [
            Segment(start: 1, end: 2, speaker: "A", text: "Opening"),
            Segment(start: 7, end: 8, speaker: "A", text: "Closing")
        ])
        let solo = Conversation(clip: source.clip, date: source.date, runs: [run], insights: nil)
        let pending = item(10, "Pending")
        let waiting = Conversation(clip: pending.clip, date: pending.date, runs: [], insights: nil)
        let failed = item(20, "Failed")
        let failure = Transcript(recording: failed.clip, engine: "Test", version: "1", elapsed: 1, segments: [],
                                 failure: "Could not transcribe")
        let error = Conversation(clip: failed.clip, date: failed.date, runs: [failure], insights: nil)
        let spans = [
            TimelineSpan(source: SourceRange(recordingID: solo.id, runID: run.id, start: 0, end: 5),
                         date: origin.addingTimeInterval(120), position: nil, continuity: .start),
            TimelineSpan(source: SourceRange(recordingID: solo.id, runID: run.id, start: 5, end: 10),
                         date: origin, position: nil, continuity: .uncertain)
        ]
        let index = BrowseIndex(items: [solo, waiting, error], groups: [], spans: spans)
        let line = index.recordingPreview(for: solo)
        XCTAssertEqual(line.text, "Opening")
        XCTAssertEqual(line.timestamp.date, origin.addingTimeInterval(121))
        XCTAssertEqual(index.recordingPreview(for: waiting).text, waiting.preview)
        XCTAssertEqual(index.recordingPreview(for: error).text, error.preview)
        let expected = ["Opening", error.preview, waiting.preview]
        XCTAssertEqual(index.history(.legacy).map(\.title), expected)
    }

    func testLegacyUsesLaterSpanAndKeepsSpeakerPositions() throws {
        let source = item(0, "First")
        let parts = [Segment(start: 1, end: 2, speaker: "A", text: "First"),
                     Segment(start: 7, end: 8, speaker: "B", text: "Second")]
        let run = Transcript(recording: source.clip, engine: "Test", version: "1", elapsed: 1, segments: parts)
        let insights = Insights(summary: "Talk", topics: [], events: [
            Moment(title: "First", start: 1, end: 2), Moment(title: "Second", start: 6, end: 8)
        ])
        let revised = Conversation(clip: source.clip, date: source.date, runs: [run], insights: insights)
        let spans = [
            TimelineSpan(source: SourceRange(recordingID: source.id, runID: run.id, start: 0, end: 5),
                         date: nil, position: nil, continuity: .start),
            TimelineSpan(source: SourceRange(recordingID: source.id, runID: run.id, start: 5, end: 10),
                         date: origin.addingTimeInterval(120), position: nil, continuity: .pause)
        ]
        let index = BrowseIndex(items: [revised], groups: [], spans: spans)
        let row = try XCTUnwrap(index.history(.legacy).first)
        XCTAssertEqual(row.date, origin.addingTimeInterval(122))
        XCTAssertFalse(row.usesSavedDate)
        XCTAssertEqual(row.messages.map(\.participant), [1, 0])
        XCTAssertEqual(row.messages.map(\.name), ["Otter", "Fox"])
        XCTAssertEqual(row.messages.map { row.messageTimes[$0.source]?.usesSavedDate }, [false, true])
        XCTAssertEqual(row.moments.map(\.date), [origin.addingTimeInterval(121), origin.addingTimeInterval(1)])
        XCTAssertEqual(row.moments.map(\.usesSavedDate), [false, true])
    }

    func testSearchRetainsOlderRunAndItsLegacyAnalysis() throws {
        let original = item(0, "Rīga")
        let old = try XCTUnwrap(original.run)
        let new = Transcript(recording: original.clip, engine: "New", version: "2", elapsed: 1,
                             segments: [Segment(start: 7, end: 9, speaker: "A", text: "Stockholm")])
        let insights = Insights(summary: "A trip", topics: ["Baltic"],
                                events: [Moment(title: "Train", start: 3, end: 4)])
        let item = Conversation(clip: original.clip, date: original.date, runs: [new, old],
                                insights: insights, analysisRunID: old.id)
        let index = BrowseIndex(items: [item], groups: [], spans: [])
        XCTAssertEqual(index.search(" RĪGA ", topic: nil).first?.focus?.runID, old.id)
        XCTAssertEqual(index.search("Stockholm", topic: "Baltic").first?.focus?.runID, new.id)
        XCTAssertEqual(index.search("trip", topic: nil).first?.title, "A trip")
        XCTAssertEqual(index.search("Baltic", topic: nil).first?.title, "Baltic · A trip")
        let moment = try XCTUnwrap(index.search("train", topic: nil).first?.focus)
        XCTAssertEqual(moment, SourceRange(recordingID: item.id, runID: old.id, start: 3, end: 4))
    }

    func testCommentSearchFollowsSourceAfterRegroupingOrOpensDetachedRecording() throws {
        let source = item(0, "Original")
        let chat = group(.conversation, [source],
                         insights: Insights(summary: "Plan", topics: ["Walk"], events: []))
        var comment = item(20, "Remember the umbrella", source: "Comment")
        comment.comment = CommentLink(groupID: UUID(), anchor: chat.draft.ranges[0])
        let index = BrowseIndex(items: [source, comment], groups: [chat], spans: [])
        let history = index.history(.all)
        XCTAssertEqual(history.count, 1)
        XCTAssertEqual(history.first?.date, origin.addingTimeInterval(22))
        XCTAssertEqual(history.first?.messages.map(\.text), ["Original"])
        XCTAssertEqual(history.first?.ranges, chat.draft.ranges)
        XCTAssertEqual(index.history(.legacy).count, 2)
        let result = try XCTUnwrap(index.search("umbrella", topic: "Walk").first)
        guard case .group(let id) = result.destination else { return XCTFail("Expected linked group") }
        XCTAssertEqual(id, chat.id)
        XCTAssertEqual(result.focus?.runID, comment.run?.id)
        let detached = BrowseIndex(items: [comment], groups: [], spans: [])
        let hit = try XCTUnwrap(detached.search("umbrella", topic: nil).first)
        guard case .recording(let clip) = hit.destination else { return XCTFail("Expected recording") }
        XCTAssertEqual(clip.id, comment.id)
        let outside = SourceRange(recordingID: source.id, runID: nil, start: 10, end: 12)
        comment.comment = CommentLink(groupID: chat.id, anchor: outside)
        let unrelated = BrowseIndex(items: [source, comment], groups: [chat], spans: [])
        XCTAssertEqual(unrelated.history(.all).first?.date, origin.addingTimeInterval(2))
    }

    func testOnlyIdenticalExcerptsCollapseAcrossRuns() throws {
        let first = item(0, "Bridge")
        let run = try XCTUnwrap(first.run)
        let other = Transcript(recording: first.clip, engine: "Second", version: "1", elapsed: 1,
                               segments: run.segments + [Segment(start: 6, end: 9, speaker: nil, text: "Bridge")])
        let revised = Conversation(clip: first.clip, date: first.date, runs: [run, other], insights: nil)
        let second = item(10, "Bridge")
        let chat = group(.conversation, [first])
        let index = BrowseIndex(items: [revised, second], groups: [chat], spans: [])
        let results = index.search("bridge", topic: nil)
        XCTAssertEqual(results.compactMap(\.focus?.recordingID), [second.id, first.id, first.id])
        XCTAssertEqual(results.compactMap(\.focus?.start), [2, 6, 2])
        XCTAssertEqual(results.last?.id, "group.\(chat.id).line.0")
    }

    func testSearchRanksLiteralThenReorderedThenCorrectedWords() {
        let exact = item(0, "Rīga bridge")
        let reordered = item(10, "Bridge near Riga")
        let typo = item(20, "Riga brdige")
        let unrelated = item(30, "Bridge near Riva")
        let index = BrowseIndex(items: [typo, reordered, exact, unrelated], groups: [], spans: [])
        XCTAssertEqual(index.search(" RIGA BRIDGE ", topic: nil).map(\.title),
                       ["Rīga bridge", "Bridge near Riga", "Bridge near Riva", "Riga brdige"])
        XCTAssertEqual(index.search("brid", topic: nil).first?.title, "Bridge near Riva")
        XCTAssertTrue(index.search("rig bridge missing", topic: nil).isEmpty)
        XCTAssertTrue(index.search("rig bridge 24", topic: nil).isEmpty)
        XCTAssertTrue(index.search("rga", topic: nil).isEmpty)
        XCTAssertEqual(index.search("īga", topic: nil).count, 3)
    }

    func testSearchCorrectsWordsInEveryAnalysisFieldAndRespectsTopic() {
        let source = item(0, "Morning")
        let insights = Insights(summary: "Picking up supplies", topics: ["Shopping"],
                                events: [Moment(title: "Buy batteries", start: 2, end: 3)])
        let chat = group(.conversation, [source], insights: insights)
        let index = BrowseIndex(items: [source], groups: [chat], spans: [])
        XCTAssertEqual(index.search("suplies picknig", topic: nil).first?.title, insights.summary)
        XCTAssertEqual(index.search("shoping", topic: nil).first?.title, "Shopping · Picking up supplies")
        XCTAssertEqual(index.search("bateries", topic: "Shopping").first?.momentIndex, 0)
        XCTAssertTrue(index.search("bateries", topic: "Travel").isEmpty)
    }

    func testSearchJoinsAdjacentLinesWithinOneRunAndPreservesPlayback() throws {
        let source = item(0, "First")
        let latest = try XCTUnwrap(source.run)
        let parts = [Segment(start: 1, end: 2, speaker: "A", text: "Bring the camera"),
                     Segment(start: 2, end: 4, speaker: "B", text: "And a spare battery"),
                     Segment(start: 5, end: 6, speaker: "B", text: "Then leave")]
        let old = Transcript(recording: source.clip, engine: "Old", version: "1", elapsed: 1, segments: parts)
        let revised = Conversation(clip: source.clip, date: source.date, runs: [latest, old], insights: nil)
        let index = BrowseIndex(items: [revised], groups: [], spans: [])
        let result = try XCTUnwrap(index.search("batery camera", topic: nil).first)
        XCTAssertEqual(result.messages.map(\.text), ["And a spare battery", "Bring the camera"])
        XCTAssertEqual(result.messages.map(\.participant), [1, 0])
        XCTAssertEqual(result.title, "Bring the camera And a spare battery")
        XCTAssertEqual(result.ranges.map(\.start), [1, 2])
        XCTAssertEqual(result.ranges.map(\.runID), [old.id, old.id])
        XCTAssertEqual(result.focus, result.ranges.first)
        XCTAssertTrue(index.search("camera leave", topic: nil).isEmpty)
        XCTAssertTrue(index.search("first camera", topic: nil).isEmpty)
    }
}
