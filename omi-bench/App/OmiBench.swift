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

struct PendantMicButton: View {
    @EnvironmentObject private var bridge: OmiBridge

    private var active: Bool { bridge.connected && bridge.muted == false }
    private var state: String {
        if !bridge.connected { return "Pendant disconnected" }
        if bridge.mutePending { return "Checking microphone" }
        guard let muted = bridge.muted else { return "Pendant mic unknown" }
        return muted ? "Pendant microphone muted" : "Pendant microphone on"
    }

    var body: some View {
        Button {
            bridge.toggleMute()
        } label: {
            let tint: Color = active ? .blue : .gray
            ZStack {
                if bridge.mutePending {
                    ProgressView().tint(tint)
                } else {
                    Image(systemName: !bridge.connected || bridge.muted == nil
                          ? "questionmark.circle" : active ? "mic.fill" : "mic.slash.fill")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(tint)
                }
            }
            .offset(x: -8)
            .frame(width: 24, height: 36)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!bridge.canSetMute)
        .accessibilityIdentifier("pendant.microphone")
        .accessibilityLabel(state)
        .accessibilityHint(bridge.canSetMute ? (active ? "Mute microphone" : "Turn microphone on") : "")
    }
}

struct Library: View {
    @ObservedObject var processing: Processing
    var store: RecordingStore { processing.store }
    var pendant: PendantConnection { processing.pendant }
    @ObservedObject var bench: Bench
    let bridge: OmiBridge
    init(processing: Processing) {
        self.processing = processing
        bench = processing.bench
        bridge = processing.pendant.bridge
        var initial = LibraryLocation()
        var saved: LibraryLocation?
        if let data = try? Data(contentsOf: processing.store.root.appendingPathComponent(".library-location.json")) {
            saved = LibraryLocation(data: data)
            // Restore the tab and independent pages immediately. Validate audio links
            // against the finished archive before opening a recording or group.
            initial = saved?.restored(items: [], groups: []) ?? initial
        }
        #if DEBUG
        if CommandLine.arguments.contains(where: { ["--disposable-fixtures", "--voice-trial", "--verify-clip"].contains($0) }) {
            initial.tab = 2
        }
        #endif
        #if DEBUG && targetEnvironment(simulator)
        if GroupFixture.enabled && !GroupFixture.checksRestoration {
            initial.tab = GroupFixture.tab
            initial.query = GroupFixture.screen == "search" ? "brdige" : ""
        }
        #endif
        _location = State(initialValue: initial)
        _pendingLocation = State(initialValue: saved)
    }
    @State private var trialItems = [Conversation]()
    private var items: [Conversation] { isTrial ? trialItems : processing.archive.items }
    @State private var location: LibraryLocation
    @State private var historyRequest = 0
    @State private var currentRequest = 0
    @State private var recordingsRequest = 0
    @StateObject private var recordingPlayback = RangePlayback()
    @State private var restored = false
    @State private var pendingLocation: LibraryLocation?
    private var locationURL: URL { store.root.appendingPathComponent(".library-location.json") }
    @State private var launch = PendantLaunch()
    @State private var restoring = false
    @State private var restoreStatus: String?
    @State private var picking = false
    @State private var folder = false
    @State private var importing = false
    @State private var alert: String?
    @State private var selectedFolder: String?
    @State private var syncStates = [UUID: SyncStatus]()
    @State private var syncIssue: String?
    @State private var freeBytes: Int64?
    @State private var startedTrial = false
    @State private var testing = false
    @State private var pairingPrompt = false
    @State private var promptedForMac = false
    @AppStorage("autoSince") private var autoSince = 0.0
    @AppStorage("backfillThrough") private var backfillThrough = 0.0

    @Environment(\.scenePhase) private var phase
    #if DEBUG
    @AppStorage("keepScreenAwake") private var keepScreenAwake = true
    #endif

    var body: some View {
        Group {
            #if DEBUG && targetEnvironment(simulator)
            if GroupFixture.enabled && GroupFixture.detail {
                GroupFixtureDetail(processing: processing)
            } else {
                launchView
            }
            #else
            launchView
            #endif
        }
        .environmentObject(bridge)
        .environmentObject(bench.progress)
        .environmentObject(processing)
        .environmentObject(processing.phoneRecorder)
        .task(id: phase == .active && !isTrial && !processing.paired) {
            guard phase == .active, !isTrial, !processing.paired else { return }
            for await found in MacPairingDiscovery.nearby(phone: true) {
                guard !Task.isCancelled, !processing.paired else { return }
                if found && !promptedForMac {
                    promptedForMac = true
                    pairingPrompt = true
                }
            }
        }
        .overlay {
            if pairingPrompt {
                ZStack {
                    Color.black.opacity(0.28)
                        .ignoresSafeArea()
                    VStack(spacing: 16) {
                        HStack {
                            Label("Pair your Mac", systemImage: "laptopcomputer")
                                .font(.title2.weight(.semibold))
                            Spacer()
                            Button("Later") { pairingPrompt = false }
                                .buttonStyle(.borderless)
                        }
                        MacPairingControls(processing: processing)
                    }
                    .padding(24)
                    .frame(maxWidth: 352)
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: .rect(cornerRadius: 30))
                    .overlay {
                        RoundedRectangle(cornerRadius: 30)
                            .stroke(Color.primary.opacity(0.09), lineWidth: 1)
                    }
                    .shadow(radius: 24)
                    .padding(20)
                }
                .transition(.opacity)
                .zIndex(10)
            }
        }
        .onChange(of: processing.paired) { if processing.paired { pairingPrompt = false } }
        .onChange(of: location.paths[location.tab].last) { _, route in
            if case .page(.mac) = route, !processing.paired { pairingPrompt = true }
        }
        #if DEBUG
        .task {
            let args = CommandLine.arguments
            if !startedTrial && args.contains("--community-qa") {
                startedTrial = true
                // Reserve the inference queue while the independent import and
                // library refresh paths keep running. Never alter live evidence.
                while bench.work != nil { await bench.waitForJob() }
                testing = true
                bench.work = "Community-1 comparison"
                await CommunityTrial.run(store: store)
                bench.work = nil
                testing = false
                await processing.process()
            }
            if !startedTrial, let index = args.firstIndex(of: "--model-qa"), index + 1 < args.count {
                startedTrial = true
                testing = true
                await runModelQA(folder: args[index + 1])
                testing = false
            }
            if !startedTrial, let index = args.firstIndex(of: "--verify-playback"), index + 1 < args.count,
               let id = UUID(uuidString: args[index + 1]) {
                startedTrial = true
                await verifyPlayback(id, store: store)
            }
        }
        #endif
        #if DEBUG && targetEnvironment(simulator)
        .task {
            if GroupFixture.enabled {
                await processing.process()
                trialItems = processing.archive.items
                if GroupFixture.screen == "recordings" { bench.work = "Transcribing on this iPhone" }
                if GroupFixture.screen == "quiet", let pending = trialItems.first(where: { $0.runs.isEmpty }) {
                    bridge.showChargingFixture()
                    let job = ModelProgress.Job.transcription(pending.id)
                    let token = bench.progress.begin(job)
                    bench.progress.report(job, percent: 42, token: token)
                }
                if GroupFixture.checksRestoration {
                    restoreLocation()
                    // Drive the same bound navigation state as the live app.
                    if let target = GroupFixture.initialLocation(processing.archive) {
                        location = target
                    }
                    await Task.yield()
                }
                await GroupFixture.verify(processing.archive, store: store, location: location)
            }
        }
        #endif
        #if DEBUG
        .onChange(of: phase == .active && keepScreenAwake, initial: true) { _, awake in
            UIApplication.shared.isIdleTimerDisabled = awake
            let state = UIApplication.shared.isIdleTimerDisabled ? "awake" : "normal"
            try? "\(ProcessInfo.processInfo.processIdentifier) \(state)".write(
                to: URL.documentsDirectory.appendingPathComponent("idle-check.txt"), atomically: true, encoding: .utf8)
        }
        #endif
        .onReceive(bridge.$verified.removeDuplicates()) { verified in
            if verified { launch.finish() }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.didReceiveMemoryWarningNotification)) { _ in
            Task { await SpeakerModel.cache.clear() }
        }
        .onChange(of: processing.libraryLoaded, initial: true) {
            restoreLocation()
        }
        .onChange(of: location) { saveLocation() }
        .onChange(of: phase, initial: true) {
            guard !isTrial else { return }
            processing.phaseChanged(phase)
            if phase == .active {
                if launch.shouldScan(verified: bridge.verified, hasSelection: bridge.remembered != nil) {
                    bridge.scan()
                }
                Task { await reload(refreshArchive: false) }
            }
        }
    }

    @ViewBuilder private var launchView: some View {
        if !launch.finished && !bridge.verified && bridge.remembered == nil && pendingLocation == nil && !isTrial {
            ConnectPendant(bridge: bridge) {
                bridge.stopDiscovery()
                launch.finish()
            }
        } else {
            libraryTabs
        }
    }

    private var isTrial: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if GroupFixture.enabled { return true }
        #endif
        #if DEBUG
        return CommandLine.arguments.contains { ["--disposable-fixtures", "--voice-trial", "--verify-clip", "--model-qa"].contains($0) }
        #else
        return false
        #endif
    }

    private var keepsLocation: Bool {
        #if DEBUG && targetEnvironment(simulator)
        if GroupFixture.enabled { return GroupFixture.checksRestoration }
        #endif
        return !isTrial
    }

    private var libraryTabs: some View {
        VStack(spacing: 0) {
            tabContent
            if !location.paths[location.tab].contains(where: { if case .page = $0 { return true }; return false }) {
                LibraryBar(tab: $location.tab, processing: processing, reselect: reselect)
            }
        }
        .disabled(testing)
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
    }

    private var tabContent: some View {
        TabView(selection: $location.tab) {
            Tab("Current", systemImage: "waveform.circle", value: LibraryLocation.current) {
                NavigationStack(path: $location.paths[LibraryLocation.current]) {
                    GroupDetail(id: nil, processing: processing, latestRequest: currentRequest)
                        .navigationDestination(for: LibraryRoute.self) { destination($0) }
                        .refreshable { await refreshLibrary() }
                }
            }
            Tab("History", systemImage: "clock", value: 0) {
                NavigationStack(path: $location.paths[0]) {
                    Browse(items: items, processing: processing, topic: $location.topic, query: $location.query,
                           path: $location.paths[0], history: true, filter: $location.filter, latestRequest: historyRequest)
                        .libraryToolbar("History", showsBack: false)
                        .navigationDestination(for: LibraryRoute.self) { destination($0) }
                        .refreshable { await refreshLibrary() }
                }
            }
            Tab("Search", systemImage: "magnifyingglass", value: 1) {
                NavigationStack(path: $location.paths[1]) {
                    Browse(items: items, processing: processing, topic: $location.topic, query: $location.query,
                           path: $location.paths[1], history: false, filter: $location.filter)
                        .searchable(text: $location.query, placement: .navigationBarDrawer(displayMode: .always),
                                    prompt: "Search transcripts, summaries and topics")
                        .libraryToolbar("Search", showsBack: false)
                        .navigationDestination(for: LibraryRoute.self) { destination($0) }
                        .refreshable { await refreshLibrary() }
                }
            }
            Tab("Recordings", systemImage: "waveform", value: 2) {
                NavigationStack(path: $location.paths[2]) {
                    let index = isTrial ? BrowseIndex(items: trialItems, groups: [], spans: []) : processing.archive.index
                    let days = isTrial ? index.recordingDays() : processing.archive.recordingDays
                    LatestList(request: recordingsRequest, newest: days.first?.recordings.first?.id,
                               last: days.last?.recordings.last?.id) {
                    List {
                        if location.showStorage {
                            Section("Storage") {
                                if let freeBytes {
                                    Text(ByteCountFormatter.string(fromByteCount: freeBytes, countStyle: .file) + " free on iPhone")
                                }
                                PendantStorageDetails()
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
                                    Button("Restore missing recordings", systemImage: "icloud.and.arrow.down") {
                                        restoreRecordings()
                                    }.disabled(restoring)
                                    if let restoreStatus { Text(restoreStatus).font(.footnote) }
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
                        if items.isEmpty && (processing.libraryLoaded || isTrial) {
                            ContentUnavailableView("No recordings yet", systemImage: "waveform", description: Text("Connect your pendant or import audio from the menu."))
                        }
                        ForEach(days) { day in
                            Section {
                                ForEach(day.recordings) { item in
                                    RecordingRow(item: item, sync: syncStates[item.id],
                                                 groups: processing.archive.groups, index: index, showDate: false) { range in
                                        recordingPlayback.toggle(range, store: store, items: items)
                                    }
                                    .id(item.id)
                                }
                            } header: {
                                LibraryDayHeader(day: day.id)
                            }
                        }
                    }
                    .listStyle(.plain)
                    .onDisappear { recordingPlayback.stop() }
                    .onChange(of: processing.phoneRecorder.state) { recordingPlayback.stop() }
                    .environmentObject(recordingPlayback)
                    }
                    .navigationTitle("Recordings")
                    .libraryToolbar("Recordings", showsBack: false, work: bench.work, issue: bench.issue,
                                    lowStorage: (freeBytes ?? .max) < 2_000_000_000)
                    .navigationDestination(for: LibraryRoute.self) { destination($0) }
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
                        await reload(refreshArchive: false)
                    }
                    .refreshable { await refreshLibrary() }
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
            }
        }
        .environment(\.libraryActions, actions)
        .onChange(of: bench.issue) { _, issue in
            if !processing.libraryLoaded && !isTrial { alert = issue }
        }
        .onChange(of: bench.revision) { Task { if !testing { await processing.process() } } }
        .onChange(of: autoSince) { Task { if !testing { await processing.process() } } }
        .onChange(of: backfillThrough) { Task { if !testing { await processing.process() } } }
        .onChange(of: location.tab) { if location.tab == 2 { Task { await reload(refreshArchive: false) } } }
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

    private func reselect(_ index: Int) {
        processing.phoneRecorder.stop()
        location.paths[index].removeAll()
        if index == 0 { historyRequest += 1 }
        if index == 2 { recordingsRequest += 1 }
        if index == LibraryLocation.current { currentRequest += 1 }
    }

    private var actions: LibraryActions {
        LibraryActions(
            open: { page in
                let index = location.tab
                if let first = location.paths[index].firstIndex(where: { if case .page = $0 { return true }; return false }) {
                    location.paths[index].removeSubrange(first...)
                }
                location.paths[index].append(.page(page))
            },
            updating: !processing.libraryLoaded && !isTrial && bench.issue == nil,
            storage: {
                location.paths[2] = []
                location.showStorage = true
                location.tab = 2
            },
            importAudio: {
                guard !importing else { return }
                location.paths[2] = []
                location.tab = 2
                folder = false
                picking = true
            }
        )
    }

    private func restoreLocation() {
        guard processing.libraryLoaded, !restored else { return }
        let shouldSave = pendingLocation != nil || location != LibraryLocation()
        if keepsLocation, let saved = pendingLocation {
            // A tap during launch takes precedence over the previous session.
            if location == saved.restored(items: [], groups: []) {
                location = saved.restored(items: processing.archive.items, groups: processing.archive.groups)
            }
            launch.finish()
        }
        pendingLocation = nil
        restored = true
        if shouldSave { saveLocation() }
    }

    private func saveLocation() {
        guard restored, keepsLocation, let data = location.encoded() else { return }
        do { try data.write(to: locationURL, options: .atomic) }
        catch { bench.issue = "Could not save the current screen." }
    }

    @ViewBuilder private func destination(_ route: LibraryRoute) -> some View {
        switch route {
        case .group(let id, let focus, let momentIndex):
            GroupDetail(id: id, processing: processing, focus: focus, momentIndex: momentIndex)
        case .recording(let id, let focus):
            if let item = items.first(where: { $0.id == id }) {
                Session(store: store, recording: item.clip, bench: bench, focus: focus)
            } else {
                ContentUnavailableView("Recording unavailable", systemImage: "waveform")
                    .libraryToolbar("Recording")
            }
        case .page(let destination): page(destination)
        }
    }

    @ViewBuilder private func page(_ destination: LibraryPage) -> some View {
        Group {
            switch destination {
            case .status: ProcessingStatus(processing: processing)
            case .mac: MacStatusView(processing: processing, pairingPrompt: $pairingPrompt, bench: bench)
            case .pendant: PendantView(connection: pendant)
            case .models: ModelsView(processing: processing, bench: bench)
            case .voices: Voices()
            case .actions: ActionView(center: processing.actions)
            }
        }
        .libraryToolbar(destination.title)
    }

    private func refreshLibrary() async {
        if bridge.automatic { bridge.syncNow() }
        await reload()
    }

    private func restoreRecordings() {
        restoring = true
        restoreStatus = "Checking iCloud Drive…"
        Task {
            defer { restoring = false }
            do {
                let count = try await PublicationQueue.shared.restore(store)
                restoreStatus = count == 0 ? "No missing recordings." : "Restored \(count) recordings. Use Models to transcribe them."
            } catch {
                restoreStatus = "Restore incomplete. " + error.localizedDescription
            }
            await processing.process(reload: true)
        }
    }

    private func reload(only id: UUID? = nil, refreshArchive: Bool = true) async {
        #if DEBUG
        if CommandLine.arguments.contains("--model-qa") { return }
        #endif
        #if DEBUG && targetEnvironment(simulator)
        if GroupFixture.enabled { return }
        #endif
        do {
            if isTrial {
                trialItems = try await Task.detached { [store] in try Conversation.load(store) }.value
            } else if id == nil && refreshArchive {
                Task { await processing.process(reload: true) }
            }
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

private struct PendantStorageDetails: View {
    @EnvironmentObject private var bridge: OmiBridge

    var body: some View {
        Text(bridge.status)
        if !bridge.storage.isEmpty { Text(bridge.storage) }
        if !bridge.deviceInfo.isEmpty { Text(bridge.deviceInfo) }
    }
}
