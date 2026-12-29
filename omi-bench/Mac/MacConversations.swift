import Foundation
import SwiftUI

/// The browsing surface for published conversations and individual recordings.
///
/// This view deliberately treats the Mac library as a read-only projection.  The
/// phone remains the owner of grouping and analysis; playback, re-analysis and
/// note creation are routed back through `MacWorker`.
struct MacConversations: View {
    @ObservedObject var worker: MacWorker
    @Binding var search: String
    @Binding var selected: UUID?
    @Binding var note: MacNoteTarget?

    @State private var filter: Filter = .all

    private enum Filter: String, CaseIterable, Identifiable {
        case all = "All"
        case today = "Today"
        case review = "Needs review"
        case speakers = "Multiple speakers"
        var id: String { rawValue }
    }

    private struct Row: Identifiable {
        let id: UUID
        let date: Date
        let title: String
        let preview: String
        let duration: Double
        let speakers: Int
        let group: SavedGroup?
        let clip: RemoteLibrary.Clip?
        let needsReview: Bool
        let isConversation: Bool
    }

    @State private var rows: [Row] = []

    private func refreshRows() async {
        let library = worker.library
        let analyses = worker.analysisResults
        let query = search
        let selection = filter
        let task = Task.detached(priority: .userInitiated) {
            Self.makeRows(library, analyses: analyses, search: query, filter: selection)
        }
        let results = await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        guard !Task.isCancelled else { return }
        rows = results
        chooseFallback()
    }

    nonisolated private static func makeRows(_ library: RemoteLibrary.Snapshot, analyses: [UUID: Insights],
                                 search: String, filter: Filter) -> [Row] {
        let clips = library.recordings
        let byID = Dictionary(clips.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var result = library.groups.compactMap { group -> Row? in
            let matching = group.draft.ranges.compactMap { byID[$0.recordingID] }
            guard let date = matching.map(\.date).max() else { return nil }
            let thread = MessageThread(lines: group.draft.segments,
                                       multipleParticipants: group.draft.kind == .conversation)
            let analysis = analyses[group.revision] ?? group.insights
            let preview = analysis?.summary ?? thread.messages.map(\.text).joined(separator: " ")
            return Row(id: group.id, date: date,
                       title: group.draft.kind == .conversation ? "Conversation" : "Monologue",
                       preview: preview.isEmpty ? "No transcript yet" : preview,
                       duration: group.draft.duration,
                       speakers: Set(thread.messages.compactMap(\.participant)).count,
                       group: group, clip: nil,
                       needsReview: analysis == nil,
                       isConversation: group.draft.kind == .conversation)
        }

        let grouped = Set(library.groups.flatMap { $0.draft.ranges.map(\.recordingID) })
        result += clips.filter { !grouped.contains($0.clip.id) }.map { clip in
            let run = clip.run
            let thread = run.map { MessageThread(run: $0, multipleParticipants: $0.speakerCount > 1) }
            let preview = run?.segments.map(\.text).joined(separator: " ")
            return Row(id: clip.clip.id, date: clip.date,
                       title: clip.clip.source == "Monologue" ? "Monologue" : "Recording",
                       preview: preview?.isEmpty == false ? preview! : (clip.runs.first?.failure ?? "Awaiting transcription"),
                       duration: clip.clip.duration,
                       speakers: thread.map { Set($0.messages.compactMap(\.participant)).count } ?? 0,
                       group: nil, clip: clip,
                       needsReview: run?.needsCoverageReview == true,
                       isConversation: (run?.speakerCount ?? 0) > 1)
        }

        let query = TranscriptQuery(search)
        return result.filter { row in
            guard !Task.isCancelled, filterAllows(row, filter) else { return false }
            guard !query.isEmpty else { return true }
            let insights = row.group.flatMap { analyses[$0.revision] ?? $0.insights }
            let searchable = [row.title, row.preview, insights?.topics.joined(separator: " ") ?? ""].joined(separator: " ")
            if query.score(for: searchable) != nil { return true }
            if let group = row.group {
                return query.matches(in: group.draft.segments.map(\.text)).isEmpty == false
            }
            return false
        }.sorted { $0.date > $1.date }
    }

    nonisolated private static func filterAllows(_ row: Row, _ filter: Filter) -> Bool {
        switch filter {
        case .all: return true
        case .today: return Calendar.current.isDateInToday(row.date)
        case .review: return row.needsReview
        case .speakers: return row.isConversation || row.speakers > 1
        }
    }

    private var current: Row? {
        if let selected, let row = rows.first(where: { $0.id == selected }) { return row }
        return rows.first
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            if worker.lastChecked == nil {
                placeholder(title: "Loading conversations…", message: "Reading the published iCloud library.")
            } else if worker.library.recordings.isEmpty && worker.library.groups.isEmpty {
                placeholder(title: "No conversations yet", message: "Published recordings and analyses will appear here.")
            } else {
                HStack(alignment: .top, spacing: 18) {
                    list
                        .frame(minWidth: 310, idealWidth: 360, maxWidth: 420)
                    detail
                        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(MacTheme.background)
        .task(id: QueryKey(scan: worker.lastChecked, search: search, filter: filter, analyzing: worker.analyzing)) {
            if !search.isEmpty { try? await Task.sleep(for: .milliseconds(160)) }
            guard !Task.isCancelled else { return }
            await refreshRows()
        }
        .onChange(of: selected) { worker.stopPlayback() }
    }

    private struct QueryKey: Equatable {
        let scan: Date?
        let search: String
        let filter: Filter
        let analyzing: UUID?
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(Filter.allCases) { option in
                        Button { filter = option } label: {
                            Text(option.rawValue)
                                .font(.subheadline.weight(.medium))
                                .foregroundStyle(filter == option ? MacTheme.background : MacTheme.muted)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 7)
                                .background(filter == option ? MacTheme.teal : MacTheme.panel,
                                            in: Capsule())
                                .overlay(Capsule().stroke(MacTheme.border))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var list: some View {
        ScrollView {
            LazyVStack(spacing: 8) {
                if rows.isEmpty {
                    Text("No matching items")
                        .foregroundStyle(MacTheme.muted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(20)
                } else {
                    ForEach(rows) { row in rowView(row) }
                }
                if worker.library.unavailable > 0 {
                    Text("\(worker.library.unavailable) item\(worker.library.unavailable == 1 ? "" : "s") unavailable")
                        .font(.caption)
                        .foregroundStyle(MacTheme.orange)
                        .padding(12)
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private func rowView(_ row: Row) -> some View {
        Button { selected = row.id } label: {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: row.isConversation ? "person.2" : "person")
                        .foregroundStyle(row.isConversation ? MacTheme.teal : MacTheme.muted)
                    Text(row.title)
                        .font(.headline)
                        .foregroundStyle(MacTheme.text)
                    Spacer()
                    Text(row.date, format: .dateTime.month(.abbreviated).day().hour().minute())
                        .font(.caption)
                        .foregroundStyle(MacTheme.muted)
                }
                Text(row.preview)
                    .font(.subheadline)
                    .foregroundStyle(MacTheme.muted)
                    .lineLimit(2)
                    .multilineTextAlignment(.leading)
                HStack(spacing: 10) {
                    Label(formatDuration(row.duration), systemImage: "clock")
                    if row.speakers > 0 { Label("\(row.speakers) speaker\(row.speakers == 1 ? "" : "s")", systemImage: "person.2") }
                    if row.needsReview { Text("Needs review").foregroundStyle(MacTheme.orange) }
                }
                .font(.caption)
                .foregroundStyle(MacTheme.muted)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(selected == row.id ? MacTheme.teal.opacity(0.16) : MacTheme.panel,
                        in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10)
                .stroke(selected == row.id ? MacTheme.teal : MacTheme.border, lineWidth: selected == row.id ? 1.5 : 1))
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var detail: some View {
        if let current {
            detailView(current)
        } else {
            placeholder(title: "Select an item", message: "Choose a conversation or recording to inspect it.")
        }
    }

    private func detailView(_ row: Row) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(row.title)
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(MacTheme.text)
                        Text(row.date, format: .dateTime.weekday(.wide).month(.wide).day().year().hour().minute())
                            .font(.callout)
                            .foregroundStyle(MacTheme.muted)
                    }
                    Spacer()
                    Button { play(row) } label: {
                        Label(isPlaying(row) ? "Stop" : "Play", systemImage: isPlaying(row) ? "stop.fill" : "play.fill")
                    }
                    .buttonStyle(.bordered)
                    Button { row.group.map { note = .comment($0) } } label: {
                        Label("Add comment", systemImage: "text.badge.plus")
                    }
                    .buttonStyle(.bordered)
                    .disabled(row.group == nil)
                }
                HStack(spacing: 14) {
                    stat("Duration", formatDuration(row.duration))
                    stat("Speakers", row.speakers == 0 ? "—" : "\(row.speakers)")
                    stat("Sources", row.group.map { "\($0.draft.ranges.count)" } ?? "1")
                }
                if let group = row.group {
                    groupDetail(group, row: row)
                } else if let clip = row.clip {
                    clipDetail(clip)
                }
            }
            .padding(22)
        }
        .macPanel()
    }

    private func groupDetail(_ group: SavedGroup, row: Row) -> some View {
        let thread = MessageThread(lines: group.draft.segments,
                                   multipleParticipants: group.draft.kind == .conversation)
        return VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(worker.analysisResults[group.revision] != nil ? "Mac analysis" :
                     group.insights == nil ? "Analysis not available" : "iPhone analysis")
                    .foregroundStyle(MacTheme.muted)
                Spacer()
                Button { worker.reanalyze(group) } label: {
                    if worker.analyzing == group.id { ProgressView().controlSize(.small) }
                    Text("Re-run analysis")
                }
                .disabled(worker.analyzing != nil)
            }
            if let insights = worker.analysisResults[group.revision] ?? group.insights {
                insightCard(insights, draft: group.draft)
            }
            ForEach(worker.notes.filter { $0.groupID == group.id }) { comment in
                VStack(alignment: .leading, spacing: 6) {
                    Label("Comment on this Mac", systemImage: "text.bubble").foregroundStyle(MacTheme.teal)
                    Text(comment.text).textSelection(.enabled)
                }
            }
            threadCard(thread)
            ForEach(worker.library.recordings.filter { item in
                guard let anchor = item.comment?.anchor else { return false }
                return group.draft.ranges.contains {
                    $0.recordingID == anchor.recordingID && $0.start <= anchor.start && anchor.start < $0.end
                }
            }) { item in
                Label("iPhone comment", systemImage: "mic").foregroundStyle(MacTheme.teal)
                clipDetail(item)
            }
        }
    }

    private func clipDetail(_ clip: RemoteLibrary.Clip) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            if let run = clip.run {
                threadCard(MessageThread(run: run, multipleParticipants: run.speakerCount > 1))
            } else {
                placeholder(title: clip.runs.first?.failure ?? "Awaiting transcription", message: "This recording has no successful transcript yet.")
            }
        }
    }

    private func insightCard(_ insights: Insights, draft: GroupDraft) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Summary").font(.headline).foregroundStyle(MacTheme.text)
            Text(insights.summary).foregroundStyle(MacTheme.text).fixedSize(horizontal: false, vertical: true)
            if !insights.topics.isEmpty {
                FlowLayout(items: insights.topics) { topic in
                    Text(topic).font(.caption).foregroundStyle(MacTheme.teal)
                        .padding(.horizontal, 9).padding(.vertical, 5)
                        .background(MacTheme.teal.opacity(0.12), in: Capsule())
                }
            }
            if !insights.events.isEmpty {
                Divider().overlay(MacTheme.border)
                Text("Key moments").font(.headline).foregroundStyle(MacTheme.text)
                ForEach(Array(insights.events.enumerated()), id: \.offset) { _, moment in
                    let ranges = draft.playback(for: moment)
                    Button { worker.togglePlayback(ranges) } label: {
                        HStack {
                            Image(systemName: worker.playing == ranges ? "stop.circle" : "play.circle")
                            Text(moment.title)
                            Spacer()
                            Text(formatDuration(moment.end - moment.start))
                        }
                        .font(.subheadline)
                        .foregroundStyle(MacTheme.muted)
                    }.buttonStyle(.plain)
                }
            }
        }
        .padding(16)
        .macPanel()
    }

    private func threadCard(_ thread: MessageThread) -> some View {
        LazyVStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Transcript").font(.headline).foregroundStyle(MacTheme.text)
                Spacer()
                Text("\(thread.messages.count) messages")
                    .font(.caption).foregroundStyle(MacTheme.muted)
            }
            ForEach(Array(thread.messages.enumerated()), id: \.offset) { _, message in
                let right = message.participant == 0
                let unknown = message.participant == nil
                let playing = worker.playing == [message.source]
                HStack {
                    if right || unknown { Spacer(minLength: 30) }
                    VStack(alignment: unknown ? .center : .leading, spacing: 4) {
                        Text(playing ? "Stop playback" : message.name).font(.caption.weight(.medium)).foregroundStyle(MacTheme.muted)
                        Button { worker.togglePlayback([message.source]) } label: {
                            Text(message.text).foregroundStyle(MacTheme.text).multilineTextAlignment(.leading)
                                .padding(.horizontal, 12).padding(.vertical, 9)
                                .background(unknown ? MacTheme.border : (right ? MacTheme.teal.opacity(0.22) : MacTheme.orange.opacity(0.18)),
                                            in: RoundedRectangle(cornerRadius: 10))
                        }.buttonStyle(.plain)
                    }
                    if !right { Spacer(minLength: 30) }
                }
            }
        }
        .padding(16)
        .macPanel()
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label.uppercased()).font(.caption2.weight(.medium)).foregroundStyle(MacTheme.muted)
            Text(value).font(.headline).foregroundStyle(MacTheme.text)
        }
        .frame(minWidth: 100, alignment: .leading)
    }

    private func placeholder(title: String, message: String) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: "text.bubble").font(.title2).foregroundStyle(MacTheme.teal)
            Text(title).font(.headline).foregroundStyle(MacTheme.text)
            Text(message).font(.callout).foregroundStyle(MacTheme.muted)
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .macPanel()
    }

    private func chooseFallback() {
        if let selected, rows.contains(where: { $0.id == selected }) { return }
        guard !rows.isEmpty else { return }
        selected = rows.first?.id
    }

    private func isPlaying(_ row: Row) -> Bool {
        let ranges = playbackRanges(for: row)
        return !ranges.isEmpty && ranges == worker.playing
    }

    private func play(_ row: Row) { worker.togglePlayback(playbackRanges(for: row)) }

    private func playbackRanges(for row: Row) -> [SourceRange] {
        if let group = row.group { return group.draft.ranges }
        if let clip = row.clip {
            return [SourceRange(recordingID: clip.clip.id, runID: clip.run?.id, start: 0, end: clip.clip.duration)]
        }
        return []
    }

    private func formatDuration(_ seconds: Double) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "—" }
        let total = Int(seconds.rounded())
        if total < 60 { return "\(total)s" }
        return "\(total / 60)m \(total % 60)s"
    }
}

private struct FlowLayout<Item: Hashable, Content: View>: View {
    let items: [Item]
    @ViewBuilder let content: (Item) -> Content
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 100), alignment: .leading)], alignment: .leading, spacing: 7) {
            ForEach(items, id: \.self, content: content)
        }
    }
}
