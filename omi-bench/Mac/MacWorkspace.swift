import SwiftUI

enum MacTheme {
    static let background = Color(red: 0.043, green: 0.067, blue: 0.090)
    static let panel = Color(red: 0.067, green: 0.106, blue: 0.137)
    static let border = Color(red: 0.16, green: 0.22, blue: 0.26)
    static let text = Color(red: 0.93, green: 0.97, blue: 0.97)
    static let muted = Color(red: 0.65, green: 0.73, blue: 0.77)
    static let teal = Color(red: 0.17, green: 0.83, blue: 0.78)
    static let orange = Color(red: 1, green: 0.70, blue: 0.36)
}

extension View {
    func macPanel() -> some View {
        background(MacTheme.panel, in: .rect(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16).stroke(MacTheme.border)
                    .allowsHitTesting(false)
            }
    }
}

struct MacWorkspace: View {
    enum Page: String, CaseIterable, Identifiable {
        case overview = "Overview", conversations = "Conversations", recordings = "Recordings"
        case voices = "Voices", notes = "Notes", activity = "Activity log", settings = "Settings"
        var id: Self { self }
        var icon: String {
            switch self {
            case .overview: "house"
            case .conversations: "bubble.left.and.bubble.right"
            case .recordings: "waveform"
            case .voices: "person.wave.2"
            case .notes: "note.text"
            case .activity: "clock.arrow.circlepath"
            case .settings: "gearshape"
            }
        }
    }

    @ObservedObject var worker: MacWorker
    @State private var page = Page.overview
    @State private var search = ""
    @State private var selected: UUID?
    @State private var note: MacNoteTarget?
    @FocusState private var searching: Bool

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider()
            VStack(spacing: 18) {
                header
                if let error = worker.issue {
                    HStack {
                        Label(error, systemImage: "exclamationmark.triangle")
                        Spacer()
                        Button("Dismiss") { worker.issue = nil }
                    }
                    .foregroundStyle(MacTheme.orange)
                }
                content
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(.horizontal, 30)
            .padding(.vertical, 24)
        }
        .background(MacTheme.background)
        .foregroundStyle(MacTheme.text)
        .tint(MacTheme.teal)
        .sheet(item: $note) { target in
            MacNoteEditor(worker: worker, target: target)
        }
        .onChange(of: page) { worker.stopPlayback() }
        .onDisappear { worker.stopPlayback() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack {
                Image(nsImage: NSApp.applicationIconImage)
                    .resizable().frame(width: 40, height: 40)
                VStack(alignment: .leading) {
                    Text("Omi Bench").font(.headline)
                    Text("Mac companion").font(.caption).foregroundStyle(MacTheme.muted)
                }
            }
            VStack(spacing: 5) {
                ForEach(Page.allCases) { item in
                    Button { page = item } label: {
                        Label(item.rawValue, systemImage: item.icon)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 14).padding(.vertical, 12)
                            .foregroundStyle(page == item ? MacTheme.teal : MacTheme.muted)
                            .background(page == item ? MacTheme.teal.opacity(0.14) : .clear, in: .rect(cornerRadius: 10))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(page == item ? .isSelected : [])
                }
            }
            Spacer()
            VStack(alignment: .leading, spacing: 12) {
                Label("iPhone connection", systemImage: "iphone").font(.headline)
                Text(worker.connectionLabel).foregroundStyle(MacTheme.muted)
                Button(worker.paired ? "Manage connection" : "Pair iPhone") { page = .settings }
                    .frame(maxWidth: .infinity)
            }
            .padding(14).macPanel()
            Text("Ro’s Omi Bench").foregroundStyle(MacTheme.muted)
        }
        .padding(16)
        .frame(width: 228)
        .background(Color.black.opacity(0.12))
    }

    private var header: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text(page == .overview ? "Omi Bench / Mac" : "Omi Bench")
                    .font(.caption.bold()).foregroundStyle(MacTheme.teal)
                Text(page == .overview ? greeting : page.rawValue)
                    .font(.system(size: 28, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                if page == .overview { Text(worker.state).foregroundStyle(MacTheme.muted) }
            }
            Spacer()
            if page == .recordings || page == .conversations {
                TextField("Search transcripts", text: $search)
                    .textFieldStyle(.roundedBorder)
                    .focused($searching)
                    .frame(maxWidth: 280)
                if !search.isEmpty {
                    Button("Clear search", systemImage: "xmark.circle") { search = "" }
                        .labelStyle(.iconOnly)
                }
            }
            if page == .notes || page == .conversations || page == .recordings {
                Button("New note", systemImage: "plus") { note = .new }
            }
            Button {
                if page != .recordings { page = .conversations }
                searching = true
            } label: {
                if page == .conversations || page == .recordings {
                    Image(systemName: "magnifyingglass")
                } else {
                    Label("⌘ K Search", systemImage: "magnifyingglass")
                }
            }
            .accessibilityLabel("Search transcripts")
            .keyboardShortcut("k", modifiers: .command)
            .help("Search transcripts")
        }
    }

    private var greeting: String {
        let hour = Calendar.current.component(.hour, from: Date())
        let part = hour < 12 ? "morning" : hour < 18 ? "afternoon" : "evening"
        return "Good \(part), Ro"
    }

    @ViewBuilder private var content: some View {
        switch page {
        case .overview: MacOverview(worker: worker, page: $page)
        case .conversations: MacConversations(worker: worker, search: $search, selected: $selected, note: $note)
        case .recordings: MacRecordings(worker: worker, search: search)
        case .voices: MacVoices(worker: worker, selected: $selected, page: $page)
        case .notes: MacNotes(worker: worker, selected: $selected, page: $page)
        case .activity: MacActivityLog(worker: worker).macPanel()
        case .settings:
            ScrollView {
                VStack(alignment: .leading) {
                    MacMenuView(worker: worker).macPanel()
                    Button("Refresh library") { worker.requestScan() }
                    DotmailSettings()
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
