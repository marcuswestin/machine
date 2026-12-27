import SwiftUI
import UniformTypeIdentifiers

@main
struct OmiBenchApp: App {
    private let storage = Result { Processing(try RecordingStore()) }

    var body: some Scene {
        WindowGroup {
            switch storage {
            case .success(let processing): Library(processing: processing).tint(.teal)
            case .failure(let error):
                ContentUnavailableView("Local storage unavailable", systemImage: "externaldrive.badge.exclamationmark",
                                       description: Text(error.localizedDescription))
            }
        }
    }
}

private struct PendantMicButton: View {
    @EnvironmentObject private var bridge: OmiBridge
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var glow = false

    private var active: Bool { bridge.connected && bridge.muted == false }
    private var state: String {
        if !bridge.connected { return "Pendant disconnected" }
        if bridge.mutePending { return "Checking microphone" }
        guard let muted = bridge.muted else { return "Pendant mic unknown" }
        return muted ? "Pendant mic off" : "Pendant mic on"
    }

    var body: some View {
        HStack {
            if let message = bridge.muteError {
                Text(message).font(.footnote).padding(8).background(.regularMaterial, in: .rect(cornerRadius: 12))
            }
            Button {
                if let muted = bridge.muted { bridge.setMuted(!muted) }
            } label: {
                ZStack {
                    if bridge.mutePending {
                        ProgressView().tint(.white)
                    } else {
                        Image(systemName: !bridge.connected || bridge.muted == nil
                              ? "questionmark.circle" : active ? "mic.fill" : "mic.slash.fill")
                            .font(.title2.weight(.semibold))
                            .foregroundStyle(.white)
                    }
                }
                .frame(width: 56, height: 56)
                .glassEffect(.regular.tint(active ? .red : .gray).interactive(), in: .circle)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!bridge.canSetMute)
            .accessibilityIdentifier("pendant.microphone")
            .accessibilityLabel(state)
            .accessibilityHint(bridge.canSetMute ? (active ? "Turn off" : "Turn on") : "")
            .background {
                if active && !reduceMotion {
                    Circle().fill(.red.opacity(glow ? 0.42 : 0.16))
                        .blur(radius: 8)
                        .onAppear { glow = true }
                        .onDisappear { glow = false }
                        .animation(.easeInOut(duration: 1.7).repeatForever(autoreverses: true), value: glow)
                }
            }
        }
        .padding(.horizontal, 18).padding(.vertical, 8)
    }
}

extension View {
    func pendantMic() -> some View {
        safeAreaInset(edge: .bottom, alignment: .trailing, spacing: 0) { PendantMicButton() }
    }
}

struct Library: View {
    let processing: Processing
    var store: RecordingStore { processing.store }
    var pendant: PendantConnection { processing.pendant }
    @ObservedObject var bench: Bench
    @ObservedObject var bridge: OmiBridge
    init(processing: Processing) {
        self.processing = processing
        bench = processing.bench
        bridge = processing.pendant.bridge
    }
    @State private var items = [Conversation]()
    @State private var topic: String?
    @State private var query = ""
    @State private var launch = PendantLaunch()
    @State private var setup = false
    @State private var models = false
    @State private var voices = false
    @State private var showStorage = false
    @State private var picking = false
    @State private var folder = false
    @State private var importing = false
    @State private var alert: String?
    @State private var selectedFolder: String?
    @State private var syncStates = [UUID: SyncStatus]()
    @State private var syncIssue: String?
    @State private var freeBytes: Int64?
    @State private var tab = 0
    @State private var startedTrial = false
    @State private var testing = false

    @Environment(\.scenePhase) private var phase
    #if DEBUG
    @AppStorage("keepScreenAwake") private var keepScreenAwake = true
    #endif

    var body: some View {
        Group {
            if !launch.finished && !bridge.verified && !isTrial {
                ConnectPendant(bridge: bridge) {
                    bridge.stopDiscovery()
                    launch.finish()
                }
            } else {
                libraryTabs
            }
        }
        .environmentObject(bridge)
        #if DEBUG
        .onChange(of: phase == .active && keepScreenAwake, initial: true) { _, awake in
            UIApplication.shared.isIdleTimerDisabled = awake
            let state = UIApplication.shared.isIdleTimerDisabled ? "awake" : "normal"
            try? "\(ProcessInfo.processInfo.processIdentifier) \(state)".write(
                to: URL.documentsDirectory.appendingPathComponent("idle-check.txt"), atomically: true, encoding: .utf8)
        }
        #endif
        .onChange(of: bridge.verified, initial: true) {
            if bridge.verified { launch.finish() }
        }
        .onChange(of: phase, initial: true) {
            guard !isTrial else { return }
            processing.phaseChanged(phase)
            if phase == .active {
                if launch.shouldScan(verified: bridge.verified, hasSelection: bridge.remembered != nil) {
                    bridge.scan()
                }
                Task { await reload() }
            }
        }
    }

    private var isTrial: Bool {
        #if DEBUG
        return CommandLine.arguments.contains { ["--disposable-fixtures", "--voice-trial", "--verify-clip"].contains($0) }
        #else
        return false
        #endif
    }

    private var libraryTabs: some View {
        TabView(selection: $tab) {
            Tab("Recordings", systemImage: "waveform", value: 0) {
                NavigationStack {
                    List {
                        if let work = bench.work { Label(work, systemImage: "waveform").font(.subheadline) }
                        if let issue = bench.issue { Text(issue).font(.footnote).foregroundStyle(.orange) }
                        if !bridge.warning.isEmpty { Text(bridge.warning).foregroundStyle(.orange) }
                        if let freeBytes, freeBytes < 2_000_000_000 { Label("Low iPhone storage", systemImage: "externaldrive.badge.exclamationmark").foregroundStyle(.orange) }
                        if showStorage {
                            Section("Storage") {
                                if let freeBytes {
                                    Text(ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file) + " free on iPhone")
                                }
                                Text(bridge.status)
                                if !bridge.storage.isEmpty { Text(bridge.storage) }
                                if !bridge.deviceInfo.isEmpty { Text(bridge.deviceInfo) }
                                if selectedFolder != nil {
                                    Text("\(syncStates.values.filter { $0 == .uploaded }.count) confirmed uploaded")
                                }
                                if selectedFolder == nil || store.customFolder {
                                    Button("Use default iCloud Drive folder", systemImage: "icloud") {
                                        do {
                                            try store.useDefaultDrive()
                                            syncStates.removeAll()
                                            Task { await reload() }
                                        } catch { alert = error.localizedDescription }
                                    }
                                }
                                if selectedFolder != nil {
                                    Label(store.customFolder ? "Chosen folder · Omi Recordings" : "iCloud Drive → Omi Recordings", systemImage: "folder.fill")
                                    if let syncIssue { Text(syncIssue).foregroundStyle(.orange) }
                                    Button("Stop automatic copies") {
                                        do {
                                            try store.stopPublishing()
                                            selectedFolder = nil
                                            syncStates.removeAll()
                                        } catch { alert = error.localizedDescription }
                                    }
                                }
                                Button("Choose a different iCloud folder", systemImage: "folder.badge.plus") {
                                    folder = true
                                    picking = true
                                }
                                Text("Automatic copies include existing and future audio, transcripts and summaries. Voice profiles and synthetic trials stay on this iPhone. For a custom folder, choose machine or Omi Recordings in iCloud Drive.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                        }
                        if items.isEmpty {
                            ContentUnavailableView("No recordings yet", systemImage: "waveform", description: Text("Connect your pendant or import audio from the menu."))
                        }
                        ForEach(items) { item in
                            RecordingRow(item: item, store: store, bench: bench, sync: syncStates[item.id]) { tag in
                                query = ""
                                topic = tag
                                tab = 2
                            }
                        }
                    }
                    .navigationTitle("Recordings")
                    .toolbar {
                        ToolbarItem(placement: .topBarLeading) {
                            Button {
                                showStorage.toggle()
                            } label: {
                                Label(bridge.draining ? "Importing" : bridge.connected ? "Connected" : "Sync",
                                      systemImage: syncIssue != nil || !bridge.warning.isEmpty ? "exclamationmark.triangle" :
                                        (bridge.automatic ? "arrow.triangle.2.circlepath" : "icloud"))
                            }
                        }
                        ToolbarItem(placement: .topBarTrailing) {
                            Menu {
                                Button("Pendant", systemImage: "antenna.radiowaves.left.and.right") { setup = true }
                                Button("Models & automation", systemImage: "cpu") { models = true }
                                Button("Remembered voices", systemImage: "person.wave.2") { voices = true }
                                Button("Storage & iCloud", systemImage: "icloud") { showStorage.toggle() }
                                Button("Import audio", systemImage: "plus.circle") { folder = false; picking = true }.disabled(importing)
                                #if DEBUG
                                Divider()
                                Toggle("Keep screen awake", systemImage: "sun.max", isOn: $keepScreenAwake)
                                #endif
                            } label: { Label("Menu", systemImage: "ellipsis.circle") }
                        }
                    }
                    .navigationDestination(isPresented: $models) { ModelsView(bench: bench) }
                    .navigationDestination(isPresented: $voices) { Voices() }
                    .sheet(isPresented: $setup) {
                        NavigationStack {
                            PendantView(connection: pendant).toolbar {
                                Button("Done") { setup = false }
                            }
                        }
                        .pendantMic()
                    }
                    .task {
                        #if DEBUG
                        if !startedTrial && CommandLine.arguments.contains("--voice-trial") {
                            startedTrial = true
                            testing = true
                            await voiceTrial()
                            testing = false
                        }
                        if !startedTrial, let index = CommandLine.arguments.firstIndex(of: "--verify-clip"),
                           index + 1 < CommandLine.arguments.count,
                           let id = UUID(uuidString: CommandLine.arguments[index + 1]) {
                            startedTrial = true
                            testing = true
                            do { try await verifyClip(id, store: store, bench: bench) }
                            catch { alert = error.localizedDescription }
                            testing = false
                        }
                        if !startedTrial && CommandLine.arguments.contains("--disposable-fixtures") {
                            startedTrial = true
                            testing = true
                            do { try await importFixtures(store, bench: bench) }
                            catch { alert = error.localizedDescription }
                            testing = false
                        }
                        #endif
                        await reload()
                    }
                    .refreshable { await reload() }
                    .fileImporter(isPresented: $picking, allowedContentTypes: folder ? [.folder] : [.audio]) { result in
                        let chooseFolder = folder
                        importing = true
                        Task {
                            defer { importing = false }
                            do {
                                let url = try result.get()
                                try await Task.detached { [store] in
                                    if chooseFolder { try store.selectFolder(url) }
                                    else { _ = try store.importAudio(url, source: url.lastPathComponent) }
                                }.value
                                await reload()
                            } catch { alert = error.localizedDescription }
                        }
                    }
                }
                .pendantMic()
            }
            Tab("History", systemImage: "clock", value: 1) {
                Browse(items: items, store: store, bench: bench, topic: $topic, query: $query, history: true)
                    .pendantMic()
            }
            Tab("Search", systemImage: "magnifyingglass", value: 2, role: .search) {
                Browse(items: items, store: store, bench: bench, topic: $topic, query: $query, history: false)
                    .searchable(text: $query, prompt: "Search all transcripts")
                    .pendantMic()
            }
        }
        .disabled(testing)
        .onChange(of: bench.revision) { Task { if !testing { await processing.process() } } }
        .overlay {
            if testing, let work = bench.work {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("Local transcription test").font(.headline)
                    Text(work).font(.subheadline)
                    Button("Cancel") { bench.cancel() }
                }.padding(24).background(.regularMaterial, in: RoundedRectangle(cornerRadius: 22))
            }
        }
        .onChange(of: tab) { if tab == 0 { Task { await reload() } } }
        .onReceive(NotificationCenter.default.publisher(for: RecordingStore.changed).receive(on: DispatchQueue.main)) { event in
            if let id = event.object as? UUID {
                syncStates[id] = nil
                Task { await reload(only: id) }
            }
        }
        .alert("Storage", isPresented: Binding(get: { alert != nil }, set: { if !$0 { alert = nil } })) {
            Button("OK") { alert = nil }
        } message: { Text(alert ?? "") }
    }

    private func reload(only id: UUID? = nil) async {
        do {
            items = try await Task.detached { [store] in try Conversation.load(store) }.value
            if !testing { Task { await processing.process() } }
            selectedFolder = store.selectedFolderName
            freeBytes = try URL.applicationSupportDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
                .volumeAvailableCapacityForImportantUsage
            if selectedFolder != nil {
                do {
                    let states = try await PublicationQueue.shared.sync(store, only: id)
                    syncStates.merge(states) { _, latest in latest }
                    if id == nil { syncIssue = nil }
                    #if DEBUG
                    let uploaded = states.values.filter { $0 == .uploaded }.count
                    try? "Default \(!store.customFolder), copied \(states.count), uploaded \(uploaded)".write(to: URL.documentsDirectory.appendingPathComponent("drive-check.txt"), atomically: true, encoding: .utf8)
                    #endif
                } catch {
                    syncIssue = "Local files retained. Pull to retry. " + error.localizedDescription
                    #if DEBUG
                    try? "Drive error \((error as NSError).domain) \((error as NSError).code)".write(to: URL.documentsDirectory.appendingPathComponent("drive-check.txt"), atomically: true, encoding: .utf8)
                    #endif
                }
            }
        } catch { alert = error.localizedDescription }
    }
}
