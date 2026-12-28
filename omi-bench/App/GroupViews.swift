import SwiftUI

extension GroupKind {
    var title: String { self == .conversation ? "Conversation" : "Monologue" }
}

struct TranscriptRows {
    struct Row: Identifiable, Sendable {
        let range: SourceRange
        let item: Conversation?
        let messages: [MessageThread.Message]
        let heading: String?
        let needsReview: Bool
        let span: TimelineSpan?
        var noWords: [SourceRange] = []
        var id: String { "\(range.recordingID)-\(range.start)" }
    }

    let current: [Row]
    let groups: [UUID: [Row]]

    init(index: BrowseIndex, stretches: [CurrentStretch], spans: [TimelineSpan], pendingReview: Set<SourceRange>) {
        let clips = Dictionary(uniqueKeysWithValues: index.items.map { ($0.id, $0) })
        let byRecording = Dictionary(grouping: spans, by: \.source.recordingID)
        func rows(_ stretch: CurrentStretch, heading: String?) -> [Row] {
            let thread = MessageThread(lines: stretch.lines, multipleParticipants: stretch.kind == .conversation)
            let byClip = Dictionary(grouping: thread.messages, by: \.source.recordingID)
            return stretch.ranges.map { range in
                let messages = (byClip[range.recordingID] ?? []).filter {
                    $0.source.runID == range.runID && $0.source.start >= range.start && $0.source.end <= range.end
                }
                let span = byRecording[range.recordingID]?.first {
                    $0.source.start <= range.start && range.start < $0.source.end
                }
                return Row(range: range, item: clips[range.recordingID], messages: messages,
                           heading: range == stretch.id ? heading : nil,
                           needsReview: span.map { pendingReview.contains($0.source) } ?? false, span: span)
            }
        }

        func compact(_ input: [Row]) -> [Row] {
            var result: [Row] = []
            for var row in input {
                if row.item?.hasNoRecognizedWords == true && row.messages.isEmpty && !row.needsReview,
                   let continuity = row.span?.continuity, continuity == .contiguous || continuity == .start {
                    if let last = result.last, !last.noWords.isEmpty {
                        result[result.count - 1].noWords.append(row.range)
                        continue
                    }
                    row.noWords = [row.range]
                }
                result.append(row)
            }
            return result
        }

        current = compact(stretches.flatMap { stretch in
            // The source header carries the timestamp. Pending clips already
            // have their own transcription status, so skip a second heading.
            rows(stretch, heading: stretch.kind?.title)
        })
        groups = Dictionary(uniqueKeysWithValues: index.groups.map { group in
            let draft = group.draft
            let stretch = CurrentStretch(kind: draft.kind, ranges: draft.ranges, lines: draft.segments)
            return (group.id, compact(rows(stretch, heading: nil)))
        })
    }
}

// Resolve the active revision on every update, including while a detail is open.
struct GroupDetail: View {
    let id: UUID?
    @ObservedObject var processing: Processing
    var focus: SourceRange? = nil
    var momentIndex: Int? = nil
    var latestRequest = 0

    var body: some View {
        if let id {
            if let group = processing.archive.groups.first(where: { $0.id == id }) {
                GroupTranscript(group: group, processing: processing, focus: focus, momentIndex: momentIndex)
                    .id(group.id)
            } else {
                ContentUnavailableView("Group changed", systemImage: "arrow.triangle.2.circlepath",
                                       description: Text("Return to the list to see the revised groups."))
                    .libraryToolbar("Group changed")
            }
        } else {
            GroupTranscript(group: nil, processing: processing, focus: focus, latestRequest: latestRequest)
        }
    }
}

private struct GroupTranscript: View {
    let group: SavedGroup?
    @ObservedObject var processing: Processing
    @ObservedObject private var bench: Bench
    @ObservedObject private var recorder: PhoneRecorder
    private let focus: SourceRange?
    private let momentIndex: Int?
    private let latestRequest: Int

    init(group: SavedGroup?, processing: Processing, focus: SourceRange?, momentIndex: Int? = nil,
         latestRequest: Int = 0) {
        self.group = group
        self.processing = processing
        self.focus = focus
        self.momentIndex = momentIndex
        self.latestRequest = latestRequest
        _scroll = State(initialValue: TranscriptScroll(focused: focus != nil))
        recorder = processing.phoneRecorder
        bench = processing.bench
    }
    private var items: [Conversation] { processing.archive.items }
    @StateObject private var playback = RangePlayback()
    @State private var scroll: TranscriptScroll
    @State private var anchorRequest = 0
    @State private var currentLimit = 80
    @State private var opened = false
    @State private var labels: [UUID: [String: String]] = [:]
    @State private var showingBookmarks = false
    @State private var bookmarks: [Bookmark] = []
    @State private var bookmarksByRow: [String: [Bookmark]] = [:]
    @State private var unplacedBookmarks: [Bookmark] = []

    private var ranges: [SourceRange] { group?.draft.ranges ?? processing.archive.current }
    private var lines: [GroupLine] { group?.draft.segments ?? processing.archive.lines }

    var body: some View {
        let index = processing.archive.index
        let comments = group.map { processing.archive.comments(for: $0) } ?? []
        let playable = ranges + comments.map(commentRange)
        let tail = Tail(range: ranges.last, line: lines.last, comment: comments.last?.id,
                        commentRun: comments.last?.runs.first?.id)
        let transcripts = processing.archive.transcripts
        let rows = group.map { transcripts.groups[$0.id] ?? [] } ?? transcripts.current
        // SwiftUI can still request old indices while a new tail is being laid out.
        // Keep the visible collection zero-based even as the library grows.
        let visibleRows = group == nil ? Array(rows.suffix(currentLimit)) : rows
        ScrollViewReader { proxy in
            List {
                if let group {
                    summary(group)
                } else {
                    PendingAudio(latest: processing.archive.latestCapture)
                }
                if let issue = playback.issue { Text(issue).foregroundStyle(.orange) }
                if rows.isEmpty && unplacedBookmarks.isEmpty && processing.libraryLoaded {
                    ContentUnavailableView("No current audio", systemImage: "waveform")
                }
                if visibleRows.count < rows.count {
                    Button("Show earlier audio", systemImage: "chevron.up") {
                        currentLimit += 80
                    }
                    .onScrollVisibilityChange { visible in
                        if visible && !scroll.following { currentLimit += 80 }
                    }
                    .listRowBackground(Color.clear)
                }
                ForEach(visibleRows) { row in
                    if let heading = row.heading, row.noWords.count <= 1 {
                        Text(heading).font(.headline).listRowBackground(Color.clear)
                    }
                    if row.noWords.count > 1 {
                        inlineBookmarks(row)
                        separator(row.noWords).id(row.id)
                    } else {
                        transcript(row, timeline: index)
                            .id(row.id)
                    }
                }
                ForEach(unplacedBookmarks) { bookmark in
                    bookmarkRow(bookmark, inList: false)
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
                commentSection(comments, timeline: index)
                if recorder.groupID == group?.id && recorder.state == .recording {
                    Label("Recording with iPhone microphone", systemImage: "mic.fill").foregroundStyle(.red)
                }
                // Leave the last message clear of the adjacent library controls.
                Color.clear.frame(height: 12)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .id("transcript.end")
            }
            .task(id: anchorRequest) {
                await Task.yield()
                guard !Task.isCancelled else { return }
                if !opened, let focus, !scroll.following, !scroll.userScrolling {
                    proxy.scrollTo(focusID(focus), anchor: .center)
                } else if scroll.following && !scroll.userScrolling {
                    proxy.scrollTo("transcript.end", anchor: .bottom)
                }
                opened = true
            }
            .onChange(of: tail) {
                guard opened, scroll.contentArrived() else { return }
                anchorRequest += 1
            }
            .onChange(of: processing.bookmarks.last?.id) {
                guard group == nil, opened, scroll.contentArrived() else { return }
                anchorRequest += 1
            }
            .onChange(of: latestRequest) {
                scroll.jumpToLatest()
                if group == nil { currentLimit = 80 }
                withAnimation { proxy.scrollTo("transcript.end", anchor: .bottom) }
            }
            .onScrollPhaseChange { old, phase, context in
                let layout = Layout(context.geometry)
                scroll.phaseChanged(userDriven: phase == .tracking || phase == .interacting || phase == .decelerating,
                                    atBottom: layout.atBottom)
                if old == .animating && phase == .idle && scroll.following && !layout.atBottom {
                    anchorRequest += 1
                }
            }
            .onScrollGeometryChange(for: Layout.self, of: Layout.init) { old, new in
                let resized = old.contentHeight != new.contentHeight || old.viewportHeight != new.viewportHeight
                if scroll.geometryChanged(resized: resized, atBottom: new.atBottom) {
                    anchorRequest += 1
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if !scroll.following {
                    HStack {
                        Spacer()
                        Button("Go to latest", systemImage: "arrow.down") {
                            scroll.jumpToLatest()
                            withAnimation { proxy.scrollTo("transcript.end", anchor: .bottom) }
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.glass)
                        .padding(.trailing, 16)
                        .padding(.bottom, 12)
                        .accessibilityIdentifier("transcript.latest")
                        .accessibilityHint("Scroll to the newest message")
                    }
                }
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if group == nil && !bookmarks.isEmpty {
                let waiting = bookmarks.filter { $0.source == nil }.count
                Button {
                    playback.stop()
                    showingBookmarks = true
                } label: {
                    HStack {
                        Label("Bookmarks (\(bookmarks.count))", systemImage: "bookmark.fill")
                        Spacer()
                        if waiting > 0 { Text("\(waiting) waiting for audio").foregroundStyle(.secondary) }
                        Image(systemName: "chevron.right").foregroundStyle(.secondary)
                    }
                    .font(.subheadline)
                    .padding(.horizontal, 16)
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .background(.regularMaterial)
                .accessibilityIdentifier("bookmarks.open")
            }
        }
        .sheet(isPresented: $showingBookmarks, onDismiss: { playback.stop() }) {
            NavigationStack {
                List {
                    if let issue = playback.issue { Text(issue).foregroundStyle(.orange) }
                    ForEach(bookmarks) { bookmark in
                        bookmarkRow(bookmark, inList: true)
                    }
                }
                .listStyle(.plain)
                .accessibilityIdentifier("bookmarks.list")
                .navigationTitle("Bookmarks")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    Button("Done") { showingBookmarks = false }
                }
            }
            .presentationDetents([.medium, .large])
        }
        .task(id: BookmarkKey(snapshot: processing.snapshot, ids: processing.bookmarks.map(\.id))) {
            await updateBookmarks(rows)
        }
        .listStyle(.plain)
        .libraryToolbar(group?.draft.kind.title ?? "Current", showsBack: group != nil)
        .navigationTitle(group?.draft.kind.title ?? "Current")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: group?.revision) {
            guard group != nil else { return }
            var confirmed: [UUID: [String: String]] = [:]
            for id in Set(ranges.compactMap(\.runID)) {
                if let names = try? await VoiceVault.shared.names(run: id), !names.isEmpty {
                    confirmed[id] = names
                }
            }
            if !Task.isCancelled { labels = confirmed }
        }
        .onAppear { processing.visibleGroupID = group?.id }
        .onDisappear {
            playback.stop()
            recorder.stop()
            if processing.visibleGroupID == group?.id { processing.visibleGroupID = nil }
        }
        .onChange(of: recorder.state) { if recorder.state != .idle { playback.stop() } }
        .onChange(of: playable) {
            if !showingBookmarks { playback.retain(in: playable + bookmarks.compactMap(\.source)) }
        }
        .accessibilityIdentifier(group == nil ? "current.transcript" : "group.transcript")
    }

    private struct Layout: Equatable {
        let contentHeight: CGFloat
        let viewportHeight: CGFloat
        let atBottom: Bool

        init(_ geometry: ScrollGeometry) {
            contentHeight = geometry.contentSize.height
            viewportHeight = geometry.containerSize.height - geometry.contentInsets.top - geometry.contentInsets.bottom
            let distance = contentHeight + geometry.contentInsets.bottom - geometry.visibleRect.maxY
            atBottom = distance <= 1
        }
    }

    private struct Tail: Equatable {
        let range: SourceRange?
        let line: GroupLine?
        let comment: UUID?
        let commentRun: UUID?
    }

    private typealias Row = TranscriptRows.Row

    private struct BookmarkKey: Equatable {
        let snapshot: Int
        let ids: [UUID]
    }

    private struct Bookmark: Identifiable, Sendable {
        let mark: PendantBookmark
        let anchor: PendantBookmark.Anchor?
        var source: SourceRange? { anchor?.excerpt }
        var id: UUID { mark.id }
    }

    private func updateBookmarks(_ rows: [Row]) async {
        guard !processing.bookmarks.isEmpty else {
            bookmarks = []
            bookmarksByRow = [:]
            unplacedBookmarks = []
            showingBookmarks = false
            return
        }
        let spans = processing.libraryLoaded ? processing.archive.spans : []
        let marks = processing.bookmarks
        let current = group == nil
        let projection = Task.detached(priority: .userInitiated) { [items] in
            let available = Set(items.map(\.id))
            let resolved = marks.sorted { $0.date > $1.date }.map { mark in
                let anchor = mark.anchor(in: spans)
                return Bookmark(mark: mark, anchor: anchor.flatMap { available.contains($0.recordingID) ? $0 : nil })
            }
            // Place the event at its own offset, even if playback spans a boundary.
            var byRow: [String: [Bookmark]] = [:]
            var unplaced: [Bookmark] = []
            for bookmark in resolved.reversed() {
                guard let anchor = bookmark.anchor else {
                    if current { unplaced.append(bookmark) }
                    continue
                }
                if let row = rows.first(where: { anchor.belongs(to: $0.range) || $0.noWords.contains(where: anchor.belongs) }) {
                    byRow[row.id, default: []].append(bookmark)
                }
            }
            return (resolved, byRow, unplaced)
        }
        let (resolved, byRow, unplaced) = await projection.value
        guard !Task.isCancelled else { return }
        if let active = playback.active.first, bookmarks.contains(where: { $0.source == active }),
           !resolved.contains(where: { $0.source == active }) { playback.stop() }
        bookmarks = resolved
        bookmarksByRow = byRow
        unplacedBookmarks = unplaced
        #if DEBUG && targetEnvironment(simulator)
        if group == nil && GroupFixture.enabled && GroupFixture.screen == "bookmarks" {
            showingBookmarks = true
        }
        #endif
    }

    private func inlineBookmarks(_ row: Row) -> some View {
        ForEach(bookmarksByRow[row.id] ?? []) { bookmark in
            bookmarkRow(bookmark, inList: false)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
        }
    }

    private func bookmarkRow(_ bookmark: Bookmark, inList: Bool) -> some View {
        let date = bookmark.mark.date.formatted(date: inList ? .abbreviated : .omitted, time: .standard)
        let label = "\(bookmark.mark.gesture.rawValue) · \(date)"
        return HStack {
            if let source = bookmark.source {
                let playing = playback.active == [source]
                Button {
                    playback.toggle(source, store: processing.store, items: items)
                } label: {
                    HStack {
                        Label(label, systemImage: "bookmark.fill")
                        Spacer()
                        Image(systemName: playing ? "stop.circle.fill" : "play.circle.fill").font(.title3)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .disabled(recorder.state != .idle)
                .accessibilityLabel("\(playing ? "Stop" : "Play") bookmark from \(label)")
                .accessibilityIdentifier("bookmarks.play.\(bookmark.id)")
            } else {
                Label(label, systemImage: "bookmark")
                Spacer()
                Text("Waiting for audio").foregroundStyle(.secondary)
                    .accessibilityIdentifier("bookmarks.waiting.\(bookmark.id)")
            }
        }
        .font(inList ? .body : .caption)
        .frame(minHeight: 44)
        .contextMenu {
            Button("Remove bookmark", systemImage: "trash", role: .destructive) {
                if let source = bookmark.source, playback.active == [source] { playback.stop() }
                processing.removeBookmark(bookmark.mark)
            }
        }
    }

    private func lineID(_ source: SourceRange) -> String {
        "line.\(source.recordingID).\(source.runID?.uuidString ?? "pending").\(source.start).\(source.end)"
    }

    private func focusID(_ source: SourceRange) -> String {
        if let momentIndex { return "moment.\(momentIndex)" }
        return lineID(source)
    }

    @ViewBuilder private func commentSection(_ comments: [Conversation], timeline: BrowseIndex) -> some View {
        if !comments.isEmpty {
            Section("Comments") {
                ForEach(comments) { item in
                    commentRow(item, timeline: timeline)
                }
            }
        }
    }

    private func commentRange(_ item: Conversation) -> SourceRange {
        let runID = item.runs.first(where: { $0.id == focus?.runID })?.id ?? item.run?.id
        return SourceRange(recordingID: item.id, runID: runID, start: 0, end: item.clip.duration)
    }

    @ViewBuilder private func commentRow(_ item: Conversation, timeline: BrowseIndex) -> some View {
        let range = commentRange(item)
        let run = item.runs.first { $0.id == range.runID }
        sourceHeader(range, item: item, timeline: timeline, hasMessages: run?.segments.isEmpty == false)
            .id(item.id)
            .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        if let run {
            let thread = MessageThread(run: run)
            ForEach(run.segments.indices, id: \.self) { position in
                let message = thread.messages[position]
                Button {
                    playback.toggle(message.source, store: processing.store, items: items)
                } label: {
                    MessageBubble(text: message.text, participant: message.participant, name: message.name,
                                  source: message.source, timestamp: timeline.timestamp(for: message.source))
                }
                .buttonStyle(.plain)
                .opacity(playback.active == [message.source] ? 0.65 : 1)
                .disabled(recorder.state != .idle)
                .accessibilityHint(playback.active == [message.source] ? "Stop playback" : "Play comment")
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .id(lineID(message.source))
            }
        } else {
            transcriptionStatus(item)
        }
    }

    @ViewBuilder private func transcriptionStatus(_ item: Conversation) -> some View {
        Text(item.preview).foregroundStyle(.secondary)
        if let work = bench.work {
            ProgressView(work)
        } else {
            if let issue = bench.issue { Text(issue).foregroundStyle(.orange) }
            Button(item.runs.isEmpty ? "Transcribe" : "Retry transcription", systemImage: "arrow.clockwise") {
                Task { await processing.retryTranscription(item.id) }
            }.disabled(processing.queuedIDs.contains(item.id) && bench.issue == nil)
        }
    }

    @ViewBuilder private func summary(_ group: SavedGroup) -> some View {
        if let insights = group.insights {
            Section("Summary") {
                Text(insights.summary).textSelection(.enabled)
                if !insights.topics.isEmpty {
                    Text(insights.topics.joined(separator: " · ")).foregroundStyle(.secondary)
                }
            }
            if !insights.events.isEmpty {
                Section("Moments") {
                    ForEach(insights.events.indices.sorted { insights.events[$0].start < insights.events[$1].start },
                            id: \.self) { index in
                        let event = insights.events[index]
                        let ranges = group.draft.playback(for: event)
                        let playing = playback.playing && playback.active == ranges
                        Button(event.title, systemImage: playing ? "stop.circle" : "play.circle") {
                            playback.toggle(ranges, store: processing.store, items: items)
                        }
                        .disabled(recorder.state != .idle || ranges.isEmpty)
                        .accessibilityLabel((playing ? "Stop " : "Play ") + event.title)
                        .accessibilityIdentifier("group.moment.\(index)")
                        .id("moment.\(index)")
                    }
                }
            }
        } else if group.draft.segments.isEmpty {
            Section("Transcription") {
                if let item = items.first(where: { $0.id == group.draft.ranges.first?.recordingID }) {
                    transcriptionStatus(item)
                }
            }
        } else {
            Section("Summary") {
                let state = processing.summaryStates[group.revision]
                VStack(alignment: .leading, spacing: 10) {
                    Button("Retry summary", systemImage: "arrow.clockwise") {
                        processing.retryAnalysis(group.revision)
                    }
                    .buttonStyle(.borderless)
                    .disabled(state == .queued || state == .running)
                    .accessibilityIdentifier("group.retrySummary")
                    Group {
                        switch state {
                        case .queued, .running, nil: PendingStages([.analysis], revision: group.revision)
                        case .failed(let message): Text(message).foregroundStyle(.orange)
                        }
                    }
                    .font(.footnote)
                    .frame(maxWidth: .infinity, alignment: .center)
                    .multilineTextAlignment(.center)
                }
            }
        }
    }

    private func separator(_ ranges: [SourceRange]) -> some View {
        let count = Set(ranges.map(\.recordingID)).count
        // A new silent clip may extend the separator during playback.
        let playing = !playback.active.isEmpty && playback.active.allSatisfy(ranges.contains)
        return Button {
            if playing { playback.stop() }
            else { playback.toggle(ranges, store: processing.store, items: items) }
        } label: {
            HStack(spacing: 10) {
                dashedLine
                Image(systemName: playing ? "stop.circle.fill" : "play.circle.fill")
                    .font(.title3)
                Text("\(count) recordings").font(.caption.weight(.medium))
                dashedLine
            }
            .foregroundStyle(.secondary)
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(recorder.state != .idle)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .accessibilityLabel("\(playing ? "Stop" : "Play") \(count) recordings with no recognized words")
        .accessibilityIdentifier("transcript.noWords")
    }

    private var dashedLine: some View {
        GeometryReader { geometry in
            Path { path in
                path.move(to: CGPoint(x: 0, y: 1))
                path.addLine(to: CGPoint(x: geometry.size.width, y: 1))
            }
            .stroke(style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
        }
        .frame(height: 2)
        .foregroundStyle(.secondary)
    }

    private func transcript(_ row: Row, timeline: BrowseIndex) -> some View {
        let span = row.span
        let start = span?.source.start == row.range.start ? span : nil
        let needsTranscription = row.range.runID == nil && (row.item?.runs.isEmpty ?? true)
        return Section {
            if row.messages.isEmpty && !needsTranscription {
                if row.range.runID == nil, let item = row.item {
                    NavigationLink(value: LibraryRoute.recording(id: item.id, focus: nil)) {
                        Text(item.preview).foregroundStyle(.secondary)
                    }
                } else {
                    Text("No words recognized in this range")
                        .foregroundStyle(.secondary)
                }
            }
            ForEach(row.messages.indices, id: \.self) { index in
                let message = row.messages[index]
                Button {
                    playback.toggle(message.source, store: processing.store, items: items)
                } label: {
                    MessageBubble(text: message.text, participant: message.participant,
                                  name: speakerLabel(message, item: row.item), source: message.source,
                                  timestamp: timeline.timestamp(for: message.source))
                }
                .buttonStyle(.plain)
                .opacity(playback.active == [message.source] ? 0.65 : 1)
                .disabled(recorder.state != .idle || row.item == nil)
                .accessibilityHint(playback.active == [message.source] ? "Stop playback" : "Play this message")
                .accessibilityIdentifier("transcript.play.\(row.id).\(index)")
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .id(lineID(message.source))
            }
        } header: {
            VStack(alignment: .leading) {
                inlineBookmarks(row)
                TranscriptStatus(recordingID: row.range.recordingID, span: start,
                                 transcription: needsTranscription, review: row.needsReview)
                sourceHeader(row.range, item: row.item, timeline: timeline, hasMessages: !row.messages.isEmpty)
                    .accessibilityIdentifier("transcript.source.\(row.id)")
            }
        }
    }

    private func sourceHeader(_ range: SourceRange, item: Conversation?, timeline: BrowseIndex,
                              hasMessages: Bool) -> some View {
        let stamp = timeline.timestamp(for: range)
        let label = stamp?.date.formatted(date: .abbreviated, time: .shortened) ?? "Time unknown"
        return HStack {
            if !hasMessages {
                let playing = playback.active == [range]
                Button(playing ? "Stop audio" : "Play audio", systemImage: playing ? "stop.circle.fill" : "play.circle.fill") {
                    playback.toggle(range, store: processing.store, items: items)
                }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .disabled(recorder.state != .idle || item == nil)
            }
            if let item {
                NavigationLink(value: LibraryRoute.recording(id: item.id, focus: nil)) {
                    Text(label)
                }
                .accessibilityLabel("Open recording from \(label)")
                .fixedSize()
            } else {
                Text(label).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .font(.caption).textCase(nil)
    }

    private func speakerLabel(_ line: MessageThread.Message, item: Conversation?) -> String {
        let label = line.name
        guard line.participant != nil, label != "You" else { return label }
        guard group != nil, let id = line.source.runID, let names = labels[id],
              let run = item?.runs.first(where: { $0.id == id }) else { return label }
        // Only show a confirmed name on its original evidence. A local match
        // cannot identify every turn assigned the same group speaker number.
        let matches = run.segments.filter { $0.start < line.source.end && $0.end > line.source.start }
        guard let speaker = matches.first?.speaker, matches.allSatisfy({ $0.speaker == speaker }),
              let name = names[speaker] else { return label }
        return label + " · " + name
    }

}

private struct TranscriptStatus: View {
    @EnvironmentObject private var bridge: OmiBridge
    let recordingID: UUID
    let span: TimelineSpan?
    let transcription: Bool
    let review: Bool

    private var waitingForAudio: Bool {
        guard let span, span.continuity == .gap else { return false }
        return bridge.awaitingImport(for: span)
    }

    var body: some View {
        let waiting = waitingForAudio
        let stages: [PendingStages.Stage] = (waiting ? [.audio] : []) +
            (transcription ? [.transcription] : []) + (review ? [.review] : [])
        HStack(spacing: 8) {
            if !stages.isEmpty {
                PendingStages(stages, recordingID: recordingID,
                              audioPercent: waiting ? span.flatMap { bridge.importPercent(for: $0) } : nil)
            }
            switch span?.continuity {
            case .gap where !waiting:
                Image(systemName: "waveform.badge.exclamationmark").accessibilityLabel("Gap in saved audio")
                    .foregroundStyle(.orange)
            case .overlap:
                Image(systemName: "square.on.square").accessibilityLabel("Overlapping audio")
                    .foregroundStyle(.orange)
            case .uncertain:
                Image(systemName: "questionmark.circle").accessibilityLabel("Capture order or timing uncertain")
                    .foregroundStyle(.orange)
            default: EmptyView()
            }
        }
        .font(.footnote)
    }
}

struct PendingStages: View {
    @Environment(\.colorScheme) private var scheme
    @EnvironmentObject private var progress: ModelProgress
    enum Stage: String {
        case audio = "Earlier audio"
        case transcription = "Transcription"
        case review = "Speaker review"
        case analysis = "Summary"

        var symbol: String {
            switch self {
            case .audio: "waveform"
            case .transcription: "text.bubble"
            case .review: "person.2"
            case .analysis: "sparkles"
            }
        }
    }

    let stages: [Stage]
    let recordingID: UUID?
    let revision: UUID?
    let audioPercent: Int?

    init(_ stages: [Stage], recordingID: UUID? = nil, revision: UUID? = nil, audioPercent: Int? = nil) {
        self.stages = stages
        self.recordingID = recordingID
        self.revision = revision
        self.audioPercent = audioPercent
    }

    private func percent(for stage: Stage) -> Int? {
        if stage == .audio { return audioPercent }
        guard let update = progress.update else { return nil }
        switch (stage, update.job) {
        case (.transcription, .transcription(let id)) where id == recordingID:
            return update.percent
        case (.review, .review(let ids)) where recordingID.map(ids.contains) == true:
            return update.percent
        case (.analysis, .summary(let id)) where id == revision:
            return update.percent
        default: return nil
        }
    }

    private var status: String {
        stages.map { stage in
            if let value = percent(for: stage) { return "\(stage.rawValue) \(value) percent complete" }
            return "Waiting for " + stage.rawValue
        }.joined(separator: ", ")
    }

    var body: some View {
        HStack(spacing: 11) {
            Image(systemName: "hourglass")
                .font(.subheadline.weight(.bold))
                .foregroundStyle(.primary)
            ForEach(stages, id: \.self) { stage in
                HStack(spacing: 4) {
                    if let value = percent(for: stage) {
                        Text("\(value)%").font(.caption2.weight(.semibold)).monospacedDigit()
                    }
                    Image(systemName: stage.symbol)
                }
            }
        }
        .font(.caption.weight(.medium))
        .foregroundStyle(scheme == .dark ? Color.white.opacity(0.68) : Color.secondary)
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(Color.primary.opacity(scheme == .dark ? 0.12 : 0.07), in: Capsule())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(status)
    }
}
