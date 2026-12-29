import SwiftUI

struct Browse: View {
    let items: [Conversation]
    @ObservedObject var processing: Processing
    @Binding var topic: String?
    @Binding var query: String
    @Binding var path: [LibraryRoute]
    let history: Bool
    @Binding var filter: BrowseIndex.Filter
    var latestRequest = 0
    @StateObject private var playback = RangePlayback()
    @EnvironmentObject private var recorder: PhoneRecorder
    @State private var results: [BrowseIndex.Entry] = []
    @State private var completed: SearchRequest?
    @State private var readingResults = false
    @State private var historyDays = [Date: [BrowseIndex.Entry]]()
    private struct HistoryRequest: Equatable {
        let filter: BrowseIndex.Filter
        let snapshot: Int
    }

    private struct SearchRequest: Equatable {
        let text: String
        let topic: String?
        let snapshot: Int

        func sameSearch(as other: Self) -> Bool {
            text == other.text && topic == other.topic
        }
    }

    var body: some View {
        let archive = processing.archive
        let index = archive.index
        let latestSearch = SearchRequest(text: query.trimmingCharacters(in: .whitespacesAndNewlines),
                                         topic: topic, snapshot: processing.snapshot)
        // Keep the visible rows in place while reading. Returning to the top
        // picks up the latest snapshot, including changes during the scroll.
        let request = readingResults && completed?.sameSearch(as: latestSearch) == true
            ? completed ?? latestSearch : latestSearch
        LatestList(request: latestRequest, newest: "history.latest") {
        List {
            if history {
                Menu {
                    ForEach(BrowseIndex.Filter.allCases) { choice in
                        Button {
                            filter = choice
                        } label: {
                            if choice == filter { Label(choice.title, systemImage: "checkmark") }
                            else { Text(choice.title) }
                        }
                        .accessibilityIdentifier("history.filter.\(choice.id)")
                    }
                } label: {
                    Label(filter.title, systemImage: "line.3.horizontal.decrease.circle")
                }
                .accessibilityIdentifier("history.filter")
                .id("history.latest")
            } else if !request.text.isEmpty, let topic {
                Button("Clear topic · \(topic)", systemImage: "xmark.circle") { self.topic = nil }
            } else if !request.text.isEmpty && !index.topics.isEmpty {
                Menu("Topics", systemImage: "number") {
                    ForEach(index.topics, id: \.self) { tag in
                        Button(tag) { topic = tag }
                    }
                }
            }
            if let issue = playback.issue, history || !request.text.isEmpty { Text(issue).foregroundStyle(.orange) }
            if history {
                historyRows()
            } else if !request.text.isEmpty {
                if results.isEmpty && completed == request && processing.libraryLoaded {
                    ContentUnavailableView.search(text: query)
                } else if completed == nil {
                    ProgressView()
                }
                ForEach(results) { result in row(result) }
            }
        }
        .listStyle(.plain)
        .onScrollGeometryChange(for: Bool.self) { geometry in
            geometry.contentOffset.y + geometry.contentInsets.top > 12
        } action: { _, awayFromTop in
            if !history { readingResults = awayFromTop }
        }
        }
        .navigationTitle(history ? "History" : "Search")
        .task(id: history ? HistoryRequest(filter: filter, snapshot: processing.snapshot) : nil) {
            guard history else { return }
            let selected = filter
            let days = await Task.detached(priority: .userInitiated) {
                let calendar = Calendar.current
                return Dictionary(grouping: index.history(selected)) { entry in
                    entry.date.map { calendar.startOfDay(for: $0) } ?? .distantPast
                }
            }.value
            if !Task.isCancelled {
                if playback.playing { retainPlayback(in: days.values.flatMap { $0 }) }
                historyDays = days
            }
        }
        .task(id: request) {
            guard !history else { return }
            if completed?.sameSearch(as: request) != true || request.text.isEmpty { playback.stop() }
            guard !request.text.isEmpty else {
                topic = nil
                completed = nil
                results = []
                readingResults = false
                return
            }
            guard completed != request else { return }
            try? await Task.sleep(for: .milliseconds(100))
            guard !Task.isCancelled else { return }
            let scan = Task.detached(priority: .userInitiated) {
                index.search(request.text, topic: request.topic)
            }
            let matches = await withTaskCancellationHandler {
                await scan.value
            } onCancel: {
                scan.cancel()
            }
            guard !Task.isCancelled else { return }
            guard !readingResults || completed?.sameSearch(as: request) != true else { return }
            retainPlayback(in: matches)
            results = matches
            completed = request
        }
        .environmentObject(playback)
        .onDisappear { playback.stop() }
        .onChange(of: recorder.state) { if recorder.state != .idle { playback.stop() } }
        .onChange(of: filter) { if history { playback.stop() } }
    }

    private func retainPlayback(in entries: [BrowseIndex.Entry]) {
        guard playback.playing else { return }
        let visible = entries.contains { entry in
            if entry.messages.isEmpty && entry.ranges == playback.active { return true }
            if history && entry.historyCount == nil && entry.moments.contains(where: { $0.ranges == playback.active }) { return true }
            return entry.messages.prefix(4).contains { [ $0.source ] == playback.active }
        }
        if !visible { playback.stop() }
    }

    @ViewBuilder private func historyRows() -> some View {
        if historyDays.isEmpty && processing.libraryLoaded {
            Text(filter == .legacy ? "No recordings yet" : "No completed groups yet")
                .foregroundStyle(.secondary)
        }
        ForEach(historyDays.keys.sorted(by: >), id: \.self) { day in
            Section {
                ForEach(historyDays[day] ?? []) { entry in
                    row(entry)
                        .padding(14)
                        .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 18))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } header: {
                LibraryDayHeader(day: day)
            }
        }
    }

    private func play(_ range: SourceRange) {
        playback.toggle(range, store: processing.store, items: items)
    }

    private func row(_ entry: BrowseIndex.Entry) -> some View {
        let preview = entry.preview(includeMoments: history)
        return VStack(alignment: .leading, spacing: 6) {
            header(entry)
            if !preview.items.isEmpty {
                MessagePreview(preview: preview, play: play) { moment in
                    header(moment).padding(.leading, 16)
                }
            }
            if let count = entry.historyCount {
                if !entry.moments.isEmpty {
                    MomentPills {
                        ForEach(entry.moments) { moment in
                            Button {
                                path.append(route(for: moment))
                            } label: {
                                HStack(spacing: 6) {
                                    Text(moment.title).lineLimit(2)
                                    if let offset = moment.momentOffset {
                                        Text(Duration.seconds(offset), format: .time(pattern: offset >= 3600 ? .hourMinuteSecond : .minuteSecond))
                                            .monospacedDigit().foregroundStyle(.secondary)
                                    }
                                }
                                .font(.caption)
                                .padding(.horizontal, 10).padding(.vertical, 7)
                                .background(Color.teal.opacity(0.13), in: Capsule())
                            }
                            .buttonStyle(.borderless)
                            .tint(.primary)
                            .accessibilityIdentifier("history." + moment.id)
                        }
                    }
                    .padding(.top, 5)
                }
                historyFooter(count: count, ranges: entry.ranges)
            }
        }
    }

    private func historyFooter(count: Int, ranges: [SourceRange]) -> some View {
        let seconds = ranges.reduce(0) { $0 + $1.end - $1.start }
        let duration = Duration.seconds(seconds).formatted(.time(pattern: seconds >= 3600 ? .hourMinuteSecond : .minuteSecond))
        return Text("\(count) \(count == 1 ? "message" : "messages") · \(duration)")
            .font(.caption2.monospacedDigit())
            .foregroundStyle(.secondary)
            .frame(maxWidth: .infinity)
            .padding(.top, 6)
    }

    private func header(_ entry: BrowseIndex.Entry) -> some View {
        HStack {
            if entry.messages.isEmpty {
                let playing = playback.active == entry.ranges
                Button {
                    playback.toggle(entry.ranges, store: processing.store, items: items)
                } label: {
                    Image(systemName: playing ? "stop.circle.fill" : "play.circle.fill").font(.title2)
                }
                .buttonStyle(.borderless)
                .accessibilityLabel("\(playing ? "Stop" : "Play") \(entry.title)")
                .disabled(entry.ranges.isEmpty || recorder.state != .idle)
            }
            // A History row can contain multiple destinations. Each tap must
            // push just the selected group or moment onto the tab's path.
            Button {
                path.append(route(for: entry))
            } label: {
                VStack(alignment: .leading, spacing: 5) {
                    if let date = entry.date {
                        let stamp = date.formatted(date: history ? .omitted : .abbreviated, time: .shortened)
                        Text(stamp)
                            .font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                    if entry.historyCount != nil || entry.messages.isEmpty || (entry.focus == nil && entry.title != entry.messages.first?.text) {
                        Text(entry.title)
                    }
                    if entry.title != entry.subtitle {
                        Text(entry.subtitle).font(.caption).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .tint(.primary)
            .accessibilityIdentifier((history ? "history." : "search.") + entry.id)
            Image(systemName: "chevron.forward").font(.caption.bold()).foregroundStyle(.tertiary)
        }
    }

    private func route(for entry: BrowseIndex.Entry) -> LibraryRoute {
        switch entry.destination {
        case .group(let id): return .group(id: id, focus: entry.focus, momentIndex: entry.momentIndex)
        case .recording(let recording): return .recording(id: recording.id, focus: entry.focus)
        }
    }
}

private struct MomentPills: Layout {
    private func positions(_ subviews: Subviews, width: CGFloat) -> ([CGRect], CGFloat) {
        var frames: [CGRect] = []
        var x: CGFloat = 0, y: CGFloat = 0, height: CGFloat = 0
        for view in subviews {
            let size = view.sizeThatFits(ProposedViewSize(width: width, height: nil))
            if x > 0 && x + size.width > width {
                x = 0
                y += height + 6
                height = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + 6
            height = max(height, size.height)
        }
        return (frames, y + height)
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? subviews.reduce(0) { $0 + $1.sizeThatFits(.unspecified).width + 6 }
        return CGSize(width: width, height: positions(subviews, width: width).1)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let frames = positions(subviews, width: bounds.width).0
        for (view, frame) in zip(subviews, frames) {
            view.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                       anchor: .topLeading, proposal: ProposedViewSize(frame.size))
        }
    }
}

struct LibraryDayHeader: View {
    let day: Date

    var body: some View {
        Text(day == .distantPast ? "Time unknown" : day.formatted(date: .complete, time: .omitted))
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.primary)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, 8)
            .background(Color(uiColor: .systemBackground))
            .accessibilityAddTraits(.isHeader)
    }
}

struct PendingAudio: View {
    @EnvironmentObject private var bridge: OmiBridge
    let latest: Date?

    var body: some View {
        if let records = bridge.pendingRecords, records > 0 {
            let prefix = latest.map { "Latest audio \($0.formatted(date: .omitted, time: .shortened)) · " } ?? ""
            Text(prefix + "\(records.formatted()) records pending")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
