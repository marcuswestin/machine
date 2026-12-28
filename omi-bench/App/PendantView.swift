import SwiftUI

@MainActor
final class ClipInbox: ObservableObject {
    @Published var latest: URL?
    @Published var message: String?
    private(set) var commitFailures = 0
    private let queue = DispatchQueue(label: "OmiBench.import", qos: .utility)

    func receive(_ audio: URL, _ raw: URL, store: RecordingStore) {
        queue.async {
            do {
                guard let id = UUID(uuidString: audio.deletingPathExtension().lastPathComponent)
                else { throw StoreError.invalidAudio }
                let clip = try store.importAudio(audio, source: "Omi pendant", rawDirectory: raw, id: id)
                DispatchQueue.main.async {
                    SyncLog(root: store.root).record(.clipSaved, background: UIApplication.shared.applicationState == .background)
                    self.latest = store.wav(clip)
                    self.message = String(format: "Saved %.1f seconds locally. Open Recordings to review.", clip.duration)
                }
            } catch {
                DispatchQueue.main.async {
                    SyncLog(root: store.root).record(.saveFailed, background: UIApplication.shared.applicationState == .background)
                    self.commitFailures += 1
                    self.message = "Could not import from spool. " + error.localizedDescription
                }
            }
        }
    }

    func waitForCommits() async {
        await withCheckedContinuation { continuation in
            queue.async {
                DispatchQueue.main.async { continuation.resume() }
            }
        }
    }
}

@MainActor
final class PendantConnection: ObservableObject {
    let inbox: ClipInbox
    let bridge: OmiBridge
    var importFailures: Int { bridge.renderFailures + inbox.commitFailures }

    func waitForImports() async {
        await bridge.waitForRendering()
        await inbox.waitForCommits()
    }

    init(store: RecordingStore) {
        let inbox = ClipInbox()
        self.inbox = inbox
        bridge = OmiBridge(spool: URL.applicationSupportDirectory.appendingPathComponent("Pendant", isDirectory: true),
                           library: store) {
            inbox.receive($0, $1, store: store)
        }
    }
}

struct ConnectPendant: View {
    @ObservedObject var bridge: OmiBridge
    let skip: () -> Void

    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(spacing: 16) {
                        Image(systemName: "antenna.radiowaves.left.and.right")
                            .font(.system(size: 46, weight: .light)).foregroundStyle(.teal)
                        Text(bridge.status).font(.headline)
                        Text(bridge.remembered == nil
                             ? "Keep your pendant nearby and select it below."
                             : "Your saved pendant reconnects when it’s in range.")
                            .font(.subheadline).foregroundStyle(.secondary)
                        if !bridge.warning.isEmpty { Text(bridge.warning).foregroundStyle(.orange) }
                    }.multilineTextAlignment(.center).frame(maxWidth: .infinity).padding(.vertical, 18)
                }.listRowBackground(Color.clear)
                if !bridge.connected && !bridge.waiting {
                    if bridge.remembered == nil {
                        if !bridge.devices.isEmpty {
                            Section("Nearby pendants") {
                                ForEach(bridge.devices) { device in
                                    Button { bridge.connect(device.id) } label: {
                                        Label(device.name + " · " + device.id.uuidString.suffix(4), systemImage: "waveform")
                                    }
                                }
                            }
                        }
                        Button("Scan again", systemImage: "arrow.clockwise") { bridge.scan() }
                    } else {
                        Button("Reconnect saved pendant") { bridge.reconnect() }
                    }
                }
                Section {
                    Button("Skip", action: skip).frame(maxWidth: .infinity)
                } footer: {
                    Text("Tap the pendant icon in the top bar to manage it later.")
                }
            }
            .listStyle(.plain)
            .navigationTitle("Connect pendant")
        }
    }
}

struct PendantView: View {
    let connection: PendantConnection

    var body: some View {
        Controls(inbox: connection.inbox, bridge: connection.bridge)
    }

    private struct Controls: View {
        @ObservedObject var inbox: ClipInbox
        @ObservedObject var bridge: OmiBridge
        @EnvironmentObject private var recorder: PhoneRecorder
        @StateObject private var playback = RangePlayback()
        @State private var confirming = false
        @State private var consent = false
        @State private var confirmingAutomatic = false
        @State private var confirmingRelease = false
        @AppStorage("pendant.tapWindowTenths") private var tapWindowTenths = 20

        var body: some View {
            ScrollViewReader { proxy in
            List {
                Section {
                    Label(bridge.status, systemImage: bridge.connected ? "link" : "antenna.radiowaves.left.and.right")
                        .font(.headline)
                    if !bridge.deviceInfo.isEmpty { Text(bridge.deviceInfo) }
                    if bridge.connected {
                        LabeledContent("Charging", value: bridge.charging.map { $0 ? "Yes" : "No" } ?? "Unavailable")
                        LabeledContent("Microphone", value: bridge.mutePending ? "Checking…" :
                                       bridge.muted.map { $0 ? "Muted" : "On" } ?? "Unavailable")
                        if let error = bridge.muteError { Text(error).foregroundStyle(.orange) }
                        Text("The pendant stays muted when disconnected. Previously recorded audio can still import.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if !bridge.storage.isEmpty { Text(bridge.storage).monospacedDigit() }
                    if bridge.fullAlertPending {
                        Button("Acknowledge storage alert") { bridge.acknowledgeFullAlert() }
                    }
                    if bridge.batteryAlertPending {
                        Button("Acknowledge low battery") { bridge.acknowledgeBatteryAlert() }
                    }
                    Stepper(value: $tapWindowTenths, in: 5...30) {
                        LabeledContent("Response window") {
                            Text("\(Double(tapWindowTenths) / 10, specifier: "%.1f") s").monospacedDigit()
                        }
                    }
                    Text("Tap again within this time after the last buzz to advance a stage.")
                        .font(.footnote).foregroundStyle(.secondary)
                    #if DEBUG
                    if bridge.canTestFullAlert {
                        Button("Test full storage alert", systemImage: "waveform") { bridge.testFullStorageAlert() }
                    }
                    #endif
                    if bridge.connected || bridge.waiting {
                        Button("Disconnect") { bridge.disconnect() }
                    } else if bridge.remembered != nil {
                        Button("Reconnect saved pendant") { bridge.reconnect() }
                    } else {
                        Button("Scan nearby", systemImage: "magnifyingglass") { bridge.scan() }
                        ForEach(bridge.devices) { device in
                            Button { bridge.connect(device.id) } label: {
                                VStack(alignment: .leading) {
                                    Text(device.name)
                                    Text(device.id.uuidString).font(.caption2).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                    if bridge.remembered != nil {
                        Button("Forget pendant", role: .destructive) { bridge.forget() }
                            .disabled(bridge.capturing || (bridge.draining && !bridge.automatic))
                    }
                } footer: {
                    Text("Reconnects automatically. Disconnect pauses it until you tap Reconnect. The pendant can keep recording independently.")
                }
                if bridge.connected || bridge.automatic {
                    Section {
                        Toggle("Import new audio automatically", isOn: Binding(
                            get: { bridge.automatic },
                            set: { enabled in
                                if enabled { confirmingAutomatic = true }
                                else { bridge.setAutomatic(false) }
                            }
                        ))
                        .disabled(!bridge.automatic && (bridge.capturing || bridge.draining))
                        if bridge.automatic {
                            ReleaseControl(enabled: bridge.releaseBackedUp, blocker: bridge.releaseBlocker,
                                           status: bridge.releaseStatus, time: bridge.releaseTime, confirming: $confirmingRelease,
                                           change: bridge.setReleaseBackedUp)
                            Button("Check for new audio") { bridge.syncNow() }
                                .disabled(!bridge.connected || bridge.draining)
                        }
                    } footer: {
                        Text("Automatic import copies new recordings. Freeing space also imports older audio and removes verified backups from the pendant. Disconnect or forget to turn both off.")
                    }
                }
                if bridge.connected && !bridge.automatic {
                    Section("Capture") {
                        if bridge.capturing || bridge.draining {
                            Button("Stop", role: .destructive) { bridge.stop() }
                        } else {
                            Toggle("Everyone has agreed to recording", isOn: $consent)
                            Button("Start disposable test", systemImage: "waveform.badge.plus") {
                                playback.stop()
                                bridge.startTest()
                            }.disabled(!consent)
                            if bridge.testPassed {
                                Button("Start live capture") { playback.stop(); bridge.startCapture() }.disabled(!consent)
                                Button("Transfer offline history…") { confirming = true }.disabled(!consent)
                            }
                        }
                    }
                    Text("For the test, speak for 30 seconds, then stop. Listen back and verify the saved recording before allowing any offline transfer.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                if let message = inbox.message {
                    Section("Local copy") {
                        Text(message)
                        if let latest = inbox.latest {
                            Button(playback.playing ? "Stop playback" : "Play latest clip",
                                   systemImage: playback.playing ? "stop.fill" : "play.fill") {
                                // A newer clip can arrive while the previous one is playing.
                                playback.toggle(url: playback.activeURL ?? latest)
                            }
                            .disabled(recorder.state != .idle || bridge.capturing)
                        }
                        if let issue = playback.issue { Text(issue).foregroundStyle(.orange) }
                    }
                }
            }
            .onChange(of: confirmingRelease) { _, pending in
                guard pending else { return }
                withAnimation { proxy.scrollTo("release.confirmation", anchor: .bottom) }
            }
            }
            .listStyle(.plain)
            .navigationTitle("Pendant")
            .onChange(of: bridge.connected) {
                consent = false
                confirmingRelease = false
            }
            .onChange(of: bridge.automatic) { confirmingRelease = false }
            .onChange(of: recorder.state) { if recorder.state != .idle { playback.stop() } }
            .onDisappear { playback.stop() }
            .confirmationDialog("Import new recordings automatically?", isPresented: $confirmingAutomatic,
                                titleVisibility: .visible) {
                Button("Everyone agrees · start automatic import") { bridge.setAutomatic(true) }
            } message: {
                Text("Only enable this with permission for future conversations. The iPhone skips the current recording boundary and copies later audio. This leaves pendant storage in use.")
            }
            .confirmationDialog("Release saved history from the pendant?", isPresented: $confirming, titleVisibility: .visible) {
                Button("I verified the clip · transfer history", role: .destructive) {
                    playback.stop()
                    bridge.drain()
                }
            } message: {
                Text("This includes existing offline conversations. Only proceed with permission for all of them. Verified local saves free space on the pendant before iCloud sync.")
            }
        }
    }
}

struct ReleaseStatus: View {
    let status: String
    let time: Date?

    var body: some View {
        HStack {
            Text(status)
            if let time {
                Spacer()
                Text(time.formatted(date: .omitted, time: .shortened)).monospacedDigit().fixedSize()
            }
        }
        .font(.footnote).foregroundStyle(.secondary)
    }
}

struct ReleaseControl: View {
    let enabled: Bool
    let blocker: String?
    let status: String
    var time: Date? = nil
    @Binding var confirming: Bool
    let change: (Bool) -> Void

    var body: some View {
        Toggle("Free pendant space after iCloud backup", isOn: Binding(
            get: { enabled },
            set: { requested in
                confirming = requested
                if !requested { change(false) }
            }
        ))
        .disabled(confirming || (!enabled && blocker != nil))
        if confirming {
            VStack(alignment: .leading, spacing: 12) {
                Text("This applies to all existing and future recordings. The iPhone removes audio from the pendant only after checking that the iCloud upload is complete and matches the local copy.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                HStack {
                    Button("Cancel") { confirming = false }
                    Spacer()
                    Button("Confirm and free space", role: .destructive) {
                        confirming = false
                        change(true)
                    }
                    .disabled(blocker != nil)
                }
                .buttonStyle(.borderless)
            }
            .id("release.confirmation")
        } else if !enabled, let blocker {
            Text(blocker).font(.footnote).foregroundStyle(.secondary)
        } else if !status.isEmpty {
            ReleaseStatus(status: status, time: time)
        }
    }
}
