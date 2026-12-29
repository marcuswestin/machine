import Foundation

struct BrowseIndex {
    enum Filter: String, Codable, CaseIterable, Identifiable {
        case all, conversations, monologues, legacy
        var id: String { rawValue }
        var title: String {
            switch self {
            case .all: "All"
            case .conversations: "Conversations"
            case .monologues: "Monologues"
            case .legacy: "Legacy recordings"
            }
        }
    }

    enum Destination {
        case group(UUID)
        case recording(Recording)
    }

    // Collapse identical lines from several runs only when both the wording
    // and original audio interval match. Distinct takes stay searchable.
    private struct Excerpt: Hashable {
        let recording: UUID
        let start: Double
        let end: Double
        let text: String
    }

    struct Timestamp {
        let date: Date
        let usesSavedDate: Bool
    }

    struct Preview {
        enum Item {
            case message(MessageThread.Message, Timestamp?)
            case moment(Entry)

            var timestamp: Timestamp? {
                switch self {
                case .message(_, let time): return time
                case .moment(let entry): return entry.timestamp
                }
            }

            var date: Date? { timestamp?.date }
        }

        let items: [Item]
        let hiddenMessages: Int

        var latestMessage: MessageThread.Message? {
            guard case .message(let message, _)? = items.first else { return nil }
            return message
        }

        init(opening: [MessageThread.Message], times: [SourceRange: Timestamp]) {
            items = opening.map { .message($0, times[$0.source]) }
            hiddenMessages = 0
        }

        init(messages: [MessageThread.Message], times: [SourceRange: Timestamp], moments: [Entry] = []) {
            let bubbles = messages.prefix(4).map { Item.message($0, times[$0.source]) }
            hiddenMessages = messages.count - bubbles.count
            items = (bubbles + moments.map(Item.moment)).sorted {
                ($0.date ?? .distantPast) > ($1.date ?? .distantPast)
            }
        }
    }

    struct Entry: Identifiable {
        let id: String
        let destination: Destination
        var title: String
        let subtitle: String
        let timestamp: Timestamp?
        var date: Date? { timestamp?.date }
        var usesSavedDate: Bool { timestamp?.usesSavedDate ?? true }
        let ranges: [SourceRange]
        let focus: SourceRange?
        let moments: [Entry]
        var messages: [MessageThread.Message]
        let messageTimes: [SourceRange: Timestamp]
        var momentIndex: Int?
        var momentOffset: TimeInterval?
        var historyCount: Int?

        func preview(includeMoments: Bool) -> Preview {
            if historyCount != nil {
                return Preview(opening: messages, times: messageTimes)
            }
            return Preview(messages: messages, times: messageTimes, moments: includeMoments ? moments : [])
        }
    }

    let items: [Conversation]
    let groups: [SavedGroup]
    private let dates: [UUID: Date]
    private let recordings: [UUID: Conversation]
    private let spans: [UUID: [TimelineSpan]]
    private let parentByComment: [UUID: SavedGroup]
    private let commentsByGroup: [UUID: [Conversation]]

    init(items: [Conversation], groups: [SavedGroup], spans: [TimelineSpan]) {
        self.items = items
        self.groups = groups
        dates = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.date) })
        recordings = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        self.spans = Dictionary(grouping: spans, by: \.source.recordingID)
        var parents = [UUID: SavedGroup]()
        var comments = [UUID: [Conversation]]()
        for item in items where item.isComment {
            guard let parent = groups.first(where: item.isComment(on:)) else { continue }
            parents[item.id] = parent
            comments[parent.id, default: []].append(item)
        }
        parentByComment = parents
        commentsByGroup = comments
    }

    var topics: [String] {
        Set(items.flatMap { $0.insights?.topics ?? [] } +
            groups.flatMap { $0.insights?.topics ?? [] }).sorted()
    }

    // Only a verified span can date a cut inside a recording. For imports
    // without a capture clock, use the library date and label it accordingly.
    func timestamp(for source: SourceRange) -> Timestamp? {
        let span = spans[source.recordingID]?.first {
            $0.source.start <= source.start && source.start < $0.source.end
        }
        return timestamp(for: source, in: span)
    }

    private func timestamp(for source: SourceRange, in span: TimelineSpan?) -> Timestamp? {
        if let span, let date = span.date {
            return Timestamp(date: date.addingTimeInterval(source.start - span.source.start), usesSavedDate: false)
        }
        guard let date = dates[source.recordingID] else { return nil }
        return Timestamp(date: date.addingTimeInterval(source.start), usesSavedDate: true)
    }

    // A single playback range can cross a gap in the capture clock.
    private func rangeTimes(_ range: SourceRange) -> [Timestamp] {
        var times = [Timestamp]()
        if let first = timestamp(for: range) { times.append(first) }
        for span in spans[range.recordingID] ?? [] where
            range.start < span.source.start && span.source.start < range.end {
            if let time = timestamp(for: span.source, in: span) { times.append(time) }
        }
        return times
    }

    private func messageTimes(_ messages: [MessageThread.Message]) -> [SourceRange: Timestamp] {
        var times = [SourceRange: Timestamp]()
        for message in messages where !message.text.isEmpty {
            times[message.source] = timestamp(for: message.source)
        }
        return times
    }

    // Participants are assigned in speaking order before sorting the preview.
    private func newestMessages(_ messages: [MessageThread.Message], times: [SourceRange: Timestamp])
        -> [MessageThread.Message] {
        messages.reversed().filter { !$0.text.isEmpty }.sorted {
            (times[$0.source]?.date ?? .distantPast) > (times[$1.source]?.date ?? .distantPast)
        }
    }

    func preview(_ thread: MessageThread) -> Preview {
        let times = messageTimes(thread.messages)
        let messages = newestMessages(thread.messages, times: times)
        return Preview(messages: messages, times: times)
    }

    struct RecordingDay: Identifiable {
        let id: Date
        let recordings: [Conversation]
    }

    func recordingDays(calendar: Calendar = .current) -> [RecordingDay] {
        let dated = items.map { (item: $0, date: recordingTimestamp(for: $0).date) }
        let days = Dictionary(grouping: dated) { calendar.startOfDay(for: $0.date) }
        return days.keys.sorted(by: >).map { day in
            let recordings = days[day, default: []].sorted { $0.date > $1.date }.map(\.item)
            return RecordingDay(id: day, recordings: recordings)
        }
    }

    func recordingTimestamp(for item: Conversation) -> Timestamp {
        recordingPreview(for: item).timestamp
    }

    func recordingPreview(for item: Conversation) -> (text: String, timestamp: Timestamp) {
        let run = item.run
        var newest: (text: String, timestamp: Timestamp)?
        for segment in run?.segments ?? [] where !segment.text.isEmpty {
            let range = SourceRange(recordingID: item.id, runID: run?.id, start: segment.start, end: segment.end)
            guard let time = timestamp(for: range), time.date >= (newest?.timestamp.date ?? .distantPast)
            else { continue }
            newest = (segment.text, time)
        }
        if let newest { return newest }
        let whole = SourceRange(recordingID: item.id, runID: run?.id, start: 0, end: item.clip.duration)
        return (item.preview, latest(rangeTimes(whole)) ?? Timestamp(date: item.date, usesSavedDate: true))
    }

    private func latest(_ times: [Timestamp]) -> Timestamp? {
        times.max {
            if $0.date == $1.date { return $0.usesSavedDate && !$1.usesSavedDate }
            return $0.date < $1.date
        }
    }

    private func entry(_ id: String, _ destination: Destination, title: String?, fallbackTitle: String = "",
                       subtitle: String, ranges: [SourceRange], focused: Bool = false,
                       messages: [MessageThread.Message] = [], showMessages: Bool = true,
                       moments: [Entry] = [], commentTimes: [Timestamp] = []) -> Entry {
        let times = messageTimes(messages)
        let content = times.isEmpty ? ranges.flatMap(rangeTimes) : Array(times.values)
        let time = latest(content + moments.compactMap(\.timestamp) + commentTimes)
        let preview = showMessages || title == nil ? newestMessages(messages, times: times) : []
        return Entry(id: id, destination: destination, title: title ?? preview.first?.text ?? fallbackTitle,
                     subtitle: subtitle,
                     timestamp: time, ranges: ranges, focus: focused ? ranges.first : nil,
                     moments: newestFirst(moments), messages: showMessages ? preview : [], messageTimes: times)
    }

    private func groupEntry(_ group: SavedGroup, history: Bool = false) -> (row: Entry, thread: MessageThread) {
        let draft = group.draft
        let kind = draft.kind == .conversation ? "Conversation" : "Monologue"
        let id = "group.\(group.id)"
        let pending = draft.ranges.first.flatMap { recordings[$0.recordingID]?.preview }
        let thread = MessageThread(lines: draft.segments, multipleParticipants: draft.kind == .conversation)
        let moments = (group.insights?.events ?? []).enumerated().map { index, event in
            var moment = entry("\(id).moment.\(index)", .group(group.id), title: event.title,
                               subtitle: "\(kind) · Moment", ranges: draft.playback(for: event), focused: true)
            moment.momentIndex = index
            moment.momentOffset = event.start
            return moment
        }
        // Comments affect recency but have independent speakers and playback.
        let commentTimes = (commentsByGroup[group.id] ?? []).compactMap { recordingEntry($0).timestamp }
        var row = entry(id, .group(group.id),
                        title: group.insights?.summary, fallbackTitle: pending ?? kind,
                        subtitle: kind, ranges: draft.ranges, messages: thread.messages,
                        showMessages: thread.isMultiSpeaker, moments: moments, commentTimes: commentTimes)
        if history {
            row.historyCount = thread.messages.count
            row.messages = Array(thread.messages.prefix(3))
            row.title = group.insights?.summary ?? (row.messages.isEmpty ? pending ?? kind : kind)
        }
        return (row, thread)
    }

    private func recordingEntry(_ item: Conversation) -> Entry {
        let id = "recording.\(item.id)"
        let source = SourceRange(recordingID: item.id, runID: item.analysisRunID ?? item.run?.id,
                                 start: 0, end: item.clip.duration)
        let label = item.isComment ? "Comment" : "Recording"
        let thread = item.run.map { run in
            MessageThread(run: run, multipleParticipants: groups.includesConversation(run))
        }
        let moments = (item.insights?.events ?? []).enumerated().map { index, event in
            let range = SourceRange(recordingID: item.id, runID: source.runID,
                                    start: event.start, end: event.end)
            var moment = entry("\(id).moment.\(index)", .recording(item.clip), title: event.title,
                               subtitle: "\(label) · Moment", ranges: [range], focused: true)
            moment.momentOffset = event.start
            return moment
        }
        return entry(id, .recording(item.clip), title: item.insights?.summary, fallbackTitle: item.preview,
                     subtitle: label, ranges: [source],
                     messages: thread?.messages ?? [], showMessages: thread?.isMultiSpeaker == true,
                     moments: moments)
    }

    private func newestFirst(_ rows: [Entry]) -> [Entry] {
        rows.sorted { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
    }

    func history(_ filter: Filter) -> [Entry] {
        if filter == .legacy { return newestFirst(items.map(recordingEntry)) }
        return newestFirst(groups.filter {
            filter == .all || (filter == .conversations && $0.draft.kind == .conversation) ||
                (filter == .monologues && $0.draft.kind == .monologue)
        }.map { groupEntry($0, history: true).row })
    }

    func search(_ text: String, topic: String?) -> [Entry] {
        guard !Task.isCancelled else { return [] }
        let query = TranscriptQuery(text)
        guard !query.isEmpty else { return [] }
        var results: [(row: Entry, score: Int)] = []
        var excerpts: Set<[Excerpt]> = []

        func includes(_ insights: Insights?) -> Bool {
            guard let topic else { return true }
            return insights?.topics.contains(topic) == true
        }

        func addAnalysis(_ row: Entry, _ insights: Insights?) {
            guard let insights else { return }
            var result = row
            var best = query.score(for: insights.summary)
            for tag in insights.topics {
                guard let score = query.score(for: tag), score < (best ?? Int.max) else { continue }
                best = score
                result.title = "\(tag) · \(row.title)"
            }
            if let best { results.append((result, best)) }
            for moment in row.moments {
                if let score = query.score(for: moment.title) { results.append((moment, score)) }
            }
        }

        func addLines(_ id: String, _ destination: Destination, _ subtitle: String,
                      _ messages: ArraySlice<MessageThread.Message>, score: Int) {
            let excerpt = messages.map {
                Excerpt(recording: $0.source.recordingID, start: $0.source.start,
                        end: $0.source.end, text: $0.text)
            }
            guard excerpts.insert(excerpt).inserted else { return }
            let row = entry(id, destination, title: messages.map(\.text).joined(separator: " "),
                            subtitle: subtitle, ranges: messages.map(\.source), focused: true,
                            messages: messages.filter { !$0.text.isEmpty })
            results.append((row, score))
        }

        let selected = groups.filter { includes($0.insights) }
        let selectedRanges = Dictionary(grouping: selected.flatMap { $0.draft.ranges }, by: \.recordingID)
        for group in selected {
            guard !Task.isCancelled else { return [] }
            let (row, thread) = groupEntry(group)
            addAnalysis(row, group.insights)
            let messages = thread.messages
            for match in query.matches(in: messages.map(\.text)) {
                addLines("\(row.id).line.\(match.indices.lowerBound)", row.destination, row.subtitle,
                         messages[match.indices], score: match.score)
            }
        }

        for item in items {
            guard !Task.isCancelled else { return [] }
            let parent = parentByComment[item.id]
            let inTopic = includes(item.insights) || (parent != nil && includes(parent?.insights))
            let ranges = selectedRanges[item.id] ?? []
            guard inTopic || !ranges.isEmpty else { continue }
            let row = recordingEntry(item)
            if includes(item.insights) { addAnalysis(row, item.insights) }
            var threads = [UUID: MessageThread]()
            for hit in item.matches(query) {
                guard inTopic || ranges.contains(where: { range in
                    hit.run.segments[hit.match.indices].allSatisfy {
                        range.start <= $0.start && $0.end <= range.end
                    }
                }) else { continue }
                let thread = threads[hit.run.id] ?? MessageThread(run: hit.run,
                                                                  multipleParticipants: groups.includesConversation(hit.run))
                threads[hit.run.id] = thread
                let destination = parent.map { Destination.group($0.id) } ?? row.destination
                addLines("\(row.id).line.\(hit.run.id).\(hit.index)", destination,
                         "\(row.subtitle) · \(hit.run.engine)", thread.messages[hit.match.indices],
                         score: hit.match.score)
            }
        }
        guard !Task.isCancelled else { return [] }
        return results.sorted {
            if $0.score != $1.score { return $0.score < $1.score }
            return ($0.row.date ?? .distantPast) > ($1.row.date ?? .distantPast)
        }.map(\.row)
    }
}
