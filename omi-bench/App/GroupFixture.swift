#if DEBUG && targetEnvironment(simulator)
import SwiftUI

// The disposable simulator supplies synthetic WAV files. Only the transcripts
// and speaker evidence are seeded. Boundaries, revisions and playback are real.
enum GroupFixture {
    static let enabled = CommandLine.arguments.contains("--group-qa")
    static let screen = CommandLine.arguments.first { $0.hasPrefix("--group-screen=") }
        .map { String($0.dropFirst("--group-screen=".count)) } ?? "history"
    static let detail = ["conversation", "monologue", "recording", "comment", "match", "status", "release"].contains(screen)
    static let tab = ["current", "quiet", "bookmarks"].contains(screen) ? LibraryLocation.current :
        screen == "search-empty" ? 1 : screen == "recordings-scroll" ? 2 :
        ["history", "search", "recordings"].firstIndex(of: screen) ?? 0
    static let checksRestoration = ["save-location", "resume-location", "save-nested", "resume-nested"].contains(screen)

    static func initialLocation(_ archive: Archive) -> LibraryLocation? {
        guard let group = archive.groups.last, let line = group.draft.segments.last else { return nil }
        var location = LibraryLocation()
        location.tab = 1
        location.query = "Sounds good"
        location.filter = .conversations
        location.paths[1] = [.group(id: group.id, focus: line.source, momentIndex: nil)]
        if screen == "save-nested" {
            location.paths[1].append(.recording(id: line.source.recordingID, focus: line.source))
        }
        return screen.hasPrefix("save-") ? location : nil
    }

    private struct Sample {
        let name: String
        let text: String
        let speaker: String
        let time: Double
    }

    private static let samples = [
        Sample(name: "thought", text: "I should bring a camera for our walk.", speaker: "A", time: 0),
        Sample(name: "question", text: "Shall we meet at the bridge after lunch?", speaker: "A", time: 30),
        Sample(name: "answer", text: "Yes, I can meet you at the bridge at two.", speaker: "B", time: 40),
        Sample(name: "reply", text: "Great, I will bring the map as well.", speaker: "A", time: 50),
        Sample(name: "unknown", text: "Sounds good.", speaker: "", time: 55),
        Sample(name: "today", text: "Remember to charge the camera before leaving.", speaker: "A", time: 300),
        Sample(name: "pending", text: "", speaker: "", time: 310),
        Sample(name: "failed", text: "", speaker: "", time: 320)
    ]

    static func load(_ store: RecordingStore) throws -> Archive {
        let existing = try store.recordings()
        let commentID = UUID(uuidString: "22222222-2222-4222-8222-222222222228")!
        guard existing.allSatisfy({ $0.source.hasPrefix("Synthetic · group ") || $0.id == commentID })
        else { throw StoreError.conflict }
        var spans: [TimelineSpan] = []
        var evidence = SpeakerEvidence()
        // Keep the imported comment later than the simulated conversation.
        let origin = Date().addingTimeInterval(-600)
        for (index, sample) in samples.enumerated() {
            let id = UUID(uuidString: "22222222-2222-4222-8222-22222222222\(index)")!
            let file = URL.documentsDirectory.appendingPathComponent(sample.name + ".wav")
            let recording = try existing.first { $0.id == id } ??
                store.importAudio(file, source: "Synthetic · group " + sample.name, id: id)
            let runs = try store.results(recording)
            if runs.isEmpty && sample.name != "pending" {
                let segments = sample.text.isEmpty ? [] : [
                    Segment(start: 0, end: recording.duration, speaker: sample.speaker.isEmpty ? nil : sample.speaker,
                            text: sample.text)
                ]
                let run = Transcript(recording: recording, engine: "Fixture", version: "1", elapsed: 1,
                                     segments: segments, failure: sample.name == "failed" ? "Fixture failure" : nil)
                try store.save(run)
            }
            let run = try store.results(recording).first { $0.failure == nil }
            let source = SourceRange(recordingID: id, runID: run?.id, start: 0, end: recording.duration)
            let continuity: Continuity = index == 0 ? .start : .pause
            spans.append(TimelineSpan(source: source, date: origin.addingTimeInterval(sample.time),
                                      position: nil, continuity: continuity))
            if run != nil {
                evidence.covered.append(source)
                evidence.turns.append(SpeechTurn(source: source, speaker: sample.speaker.isEmpty ? nil : sample.speaker,
                                                 overlap: sample.speaker.isEmpty))
            }
        }
        var items = try Conversation.load(store)
        let grouping = BoundaryDetector.evaluate(spans, items: items, evidence: evidence,
                                                 checks: [], now: origin.addingTimeInterval(400))
        let archive = GroupStore(store)
        let groups = try archive.reconcile(grouping.completed)
        guard groups.map(\.draft.kind) == [.monologue, .conversation], grouping.current.count == 3,
              grouping.lines.map(\.text) == [samples[5].text] else { throw StoreError.invalidResult }
        for group in groups where group.insights == nil {
            let conversation = group.draft.kind == .conversation
            let boundary = group.draft.ranges[0].end
            let event = Moment(title: conversation ? "Meet at the bridge" : "Pack the camera",
                               start: boundary - 0.5, end: conversation ? boundary + 0.5 : boundary)
            let summary = conversation ? "The walkers agree to meet at the bridge at two." : "Bring a camera for the walk."
            try archive.save(Insights(summary: summary, topics: ["Walk"], events: [event]), for: group)
        }
        let mixedID = UUID(uuidString: "22222222-2222-4222-8222-222222222229")!
        if !items.contains(where: { $0.id == mixedID }) {
            let file = URL.documentsDirectory.appendingPathComponent("mixed.wav")
            let clip = try store.importAudio(file, source: "Synthetic · group mixed", id: mixedID)
            let words = ["Is the park open?", "Yes, until nine.", "Maybe.", "Great!"]
            let speakers: [String?] = ["A", "B", nil, "A"]
            let parts = words.indices.map { index in
                Segment(start: clip.duration * Double(index) / 4, end: clip.duration * Double(index + 1) / 4,
                        speaker: speakers[index], text: words[index])
            }
            try store.save(Transcript(recording: clip, engine: "Fixture", version: "1", elapsed: 1, segments: parts))
        }
        if let group = groups.last, !items.contains(where: { $0.id == commentID }) {
            let file = URL.documentsDirectory.appendingPathComponent("comment.wav")
            let clip = try store.importComment(file, on: group, id: commentID)
            let part = Segment(start: 0, end: clip.duration, speaker: nil, text: "Bring an extra battery.")
            try store.save(Transcript(recording: clip, engine: "Fixture", version: "1", elapsed: 1, segments: [part]))
        }
        if screen == "quiet" {
            let file = URL.documentsDirectory.appendingPathComponent("quiet.wav")
            for index in 0..<2 {
                let clip = try store.importAudio(file, source: "Synthetic · group quiet")
                try store.save(Transcript(recording: clip, engine: "Fixture", version: "1", elapsed: 1,
                                          segments: [], failure: "No speech was recognized."))
                let range = SourceRange(recordingID: clip.id, runID: nil, start: 0, end: clip.duration)
                evidence.covered.append(range)
                spans.append(TimelineSpan(source: range, date: origin.addingTimeInterval(330 + Double(index)),
                                          position: nil, continuity: .contiguous))
            }
        }
        items = try Conversation.load(store)
        let current = BoundaryDetector.evaluate(spans, items: items, evidence: evidence,
                                                checks: [], now: origin.addingTimeInterval(400))
        if screen == "bookmarks", let index = spans.firstIndex(where: { $0.source == current.current.first }) {
            let span = spans[index]
            let position = RingPosition(device: span.source.recordingID, ring: 1, next: 1, dropped: 0)
            spans[index] = TimelineSpan(source: span.source, date: span.date, position: position, continuity: .start)
        }
        return Archive(items: items, spans: spans, stretches: current.stretches,
                       groups: try archive.activeGroups(), pendingReview: current.pendingReview)
    }

    @MainActor static func verify(_ archive: Archive, store: RecordingStore, location: LibraryLocation) async {
        let result = URL.documentsDirectory.appendingPathComponent("group-\(screen).json")
        do {
            guard let group = archive.groups.last else { throw StoreError.invalidResult }
            if checksRestoration {
                guard location.tab == 1, location.query == "Sounds good", location.filter == .conversations,
                      let line = group.draft.segments.last,
                      location.paths[1].first == .group(id: group.id, focus: line.source, momentIndex: nil),
                      location.paths[1].count == (screen.hasSuffix("nested") ? 2 : 1)
                else { throw StoreError.invalidResult }
                if screen.hasSuffix("nested") {
                    guard location.paths[1].last == .recording(id: line.source.recordingID, focus: line.source)
                    else { throw StoreError.invalidResult }
                }
            }
            if screen == "comment" {
                guard archive.comments(for: group).first?.run != nil else { throw StoreError.invalidResult }
            }
            if screen == "recording" {
                guard let run = archive.items.first(where: { $0.clip.source == "Synthetic · group mixed" })?.run,
                      MessageThread(run: run).messages.map(\.participant) == [0, 1, nil, 0]
                else { throw StoreError.invalidResult }
            }
            if screen == "quiet" {
                guard let last = archive.transcripts.current.last,
                      last.noWords == Array(archive.current.suffix(2)),
                      archive.transcripts.current.count == archive.current.count - 1 else {
                    throw StoreError.invalidResult
                }
                let playback = RangePlayback()
                let start = Date()
                playback.toggle(last.noWords, store: store, items: archive.items)
                guard playback.active == last.noWords else { throw StoreError.invalidAudio }
                while playback.playing && Date().timeIntervalSince(start) < 5 {
                    try await Task.sleep(for: .milliseconds(50))
                }
                guard !playback.playing && Date().timeIntervalSince(start) >= 0.9 else {
                    throw StoreError.invalidAudio
                }
                let clip = URL.documentsDirectory.appendingPathComponent("quiet.wav")
                playback.toggle(url: clip)
                guard playback.activeURL == clip else { throw StoreError.invalidAudio }
                playback.toggle(url: clip)
                guard !playback.playing else { throw StoreError.invalidAudio }
                playback.toggle(url: clip, from: 0.1, duration: 0.25)
                guard playback.playing else { throw StoreError.invalidAudio }
                let previewStart = Date()
                while playback.playing && Date().timeIntervalSince(previewStart) < 5 {
                    try await Task.sleep(for: .milliseconds(50))
                }
                guard !playback.playing, Date().timeIntervalSince(previewStart) >= 0.2 else {
                    throw StoreError.invalidAudio
                }
            }
            if screen == "conversation" {
                let conversation = MessageThread(lines: group.draft.segments, multipleParticipants: true)
                guard conversation.messages.map(\.participant) == [0, 1, 0, nil],
                      let event = group.insights?.events.first else { throw StoreError.invalidResult }
                let ranges = group.draft.playback(for: event)
                guard ranges.count == 2, ranges[0].start == group.draft.ranges[0].end - 0.5,
                      ranges[1].start == 0, ranges[1].end == 0.5 else { throw StoreError.invalidAudio }
                let playback = RangePlayback()
                let message = conversation.messages[0].source
                playback.toggle(message, store: store, items: archive.items)
                guard playback.playing else { throw StoreError.invalidAudio }
                playback.toggle(message, store: store, items: archive.items)
                guard !playback.playing else { throw StoreError.invalidAudio }
                playback.play(ranges, store: store, items: archive.items)
                guard playback.playing else { throw StoreError.invalidAudio }
                let start = Date()
                while playback.playing && Date().timeIntervalSince(start) < 5 {
                    try await Task.sleep(for: .milliseconds(50))
                }
                guard !playback.playing && Date().timeIntervalSince(start) >= 0.8 else {
                    throw StoreError.invalidAudio
                }
            }
            let report = ["groups": archive.groups.map { $0.id.uuidString },
                          "revisions": archive.groups.map { $0.revision.uuidString },
                          "comments": archive.comments(for: group).map { $0.id.uuidString },
                          "current": archive.current.map { $0.recordingID.uuidString }]
            let encoder = JSONEncoder()
            encoder.outputFormatting = .sortedKeys
            try encoder.encode(report).write(to: result, options: .atomic)
        } catch {
            try? error.localizedDescription.write(to: result, atomically: true, encoding: .utf8)
        }
    }
}

struct GroupFixtureDetail: View {
    @ObservedObject var processing: Processing
    @State private var confirming = true

    var body: some View {
        VStack(spacing: 0) {
            detail
            LibraryBar(tab: .constant(0), processing: processing)
        }
    }

    private var detail: some View {
        TabView {
            Tab("History", systemImage: "clock") {
            NavigationStack {
                if GroupFixture.screen == "release" {
                    List {
                        Section {
                            ReleaseControl(enabled: false, blocker: nil, status: "", confirming: $confirming) { _ in }
                        }
                    }
                    .libraryToolbar("Pendant")
                } else if GroupFixture.screen == "status" {
                    ProcessingStatus(processing: processing).libraryToolbar("Processing status")
                } else if GroupFixture.screen == "recording" {
                    if let item = processing.archive.items.first(where: { $0.clip.source == "Synthetic · group mixed" }),
                       let run = item.run {
                        let focus = MessageThread(run: run).messages.first?.source
                        Session(store: processing.store, recording: item.clip, bench: processing.bench, focus: focus)
                    }
                } else if let group = processing.archive.groups.last, GroupFixture.screen == "comment" {
                    let source = BrowseIndex(items: processing.archive.items, groups: processing.archive.groups,
                                             spans: processing.archive.spans).search("extra battery", topic: nil).first?.focus
                    GroupDetail(id: group.id, processing: processing, focus: source)
                } else if let group = processing.archive.groups.last, GroupFixture.screen == "match" {
                    GroupDetail(id: group.id, processing: processing, focus: group.draft.segments.last?.source)
                } else if let group = processing.archive.groups.first(where: { $0.draft.kind.rawValue == GroupFixture.screen }) {
                    GroupDetail(id: group.id, processing: processing)
                }
            }
            }
        }
    }
}
#endif
