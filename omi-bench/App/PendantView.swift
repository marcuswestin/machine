import AVFoundation
import SwiftUI

@MainActor
final class ClipInbox: ObservableObject {
    @Published var latest: URL?
    @Published var message: String?
    private var player: AVAudioPlayer?
    private let queue = DispatchQueue(label: "OmiBench.import", qos: .utility)

    func receive(_ audio: URL, _ raw: URL, store: RecordingStore) {
        queue.async {
            do {
                guard let id = UUID(uuidString: audio.deletingPathExtension().lastPathComponent)
                else { throw StoreError.invalidAudio }
                let clip = try store.importAudio(audio, source: "Omi pendant", rawDirectory: raw, id: id)
                DispatchQueue.main.async {
                    self.latest = store.wav(clip)
                    self.message = String(format: "Saved %.1f seconds locally. Open Recordings to review.", clip.duration)
                }
            } catch {
                DispatchQueue.main.async {
                    self.message = "Could not import from spool. " + error.localizedDescription
                }
            }
        }
    }

    func play() {
        guard let latest else { return }
        do {
            player?.stop()
            player = try ClipPlayback.play(latest)
        } catch { message = error.localizedDescription }
    }

    func stop() { player?.stop() }
}

@MainActor
final class PendantConnection: ObservableObject {
    let inbox: ClipInbox
    let bridge: OmiBridge

    init(store: RecordingStore) {
        let inbox = ClipInbox()
        self.inbox = inbox
        bridge = OmiBridge(spool: URL.applicationSupportDirectory.appendingPathComponent("Pendant", isDirectory: true)) {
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
                    Text("You can manage your pendant later in Recordings → … → Pendant.")
                }
            }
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
        @State private var confirming = false
        @State private var consent = false
        @State private var confirmingAutomatic = false

        var body: some View {
            List {
                Section {
                    Label(bridge.status, systemImage: bridge.connected ? "link" : "antenna.radiowaves.left.and.right")
                        .font(.headline)
                    if !bridge.deviceInfo.isEmpty { Text(bridge.deviceInfo) }
                    if bridge.connected {
                        LabeledContent("Charging", value: bridge.charging.map { $0 ? "Yes" : "No" } ?? "Unavailable")
                        LabeledContent("Microphone", value: bridge.mutePending ? "Checking…" :
                                       bridge.muted.map { $0 ? "Muted" : "Unmuted" } ?? "Unavailable")
                        if let error = bridge.muteError { Text(error).foregroundStyle(.orange) }
                        Text("Mute is saved on the pendant. It stops new audio capture even while disconnected.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if !bridge.storage.isEmpty { Text(bridge.storage).monospacedDigit() }
                    if !bridge.warning.isEmpty { Text(bridge.warning).foregroundStyle(.orange) }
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
                    if bridge.remembered != nil && !bridge.capturing && !bridge.draining {
                        Button("Forget pendant", role: .destructive) { bridge.forget() }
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
                            Button("Check for new audio") { bridge.syncNow() }
                                .disabled(!bridge.connected || bridge.draining)
                        }
                    } footer: {
                        Text("Imports new recordings while connected. Existing history stays on the pendant. Disconnect or forget to turn this off.")
                    }
                }
                if bridge.connected && !bridge.automatic {
                    Section("Capture") {
                        if bridge.capturing || bridge.draining {
                            Button("Stop", role: .destructive) { bridge.stop() }
                        } else {
                            Toggle("Everyone has agreed to recording", isOn: $consent)
                            Button("Start disposable test", systemImage: "waveform.badge.plus") {
                                inbox.stop()
                                bridge.startTest()
                            }.disabled(!consent)
                            if bridge.testPassed {
                                Button("Start live capture") { inbox.stop(); bridge.startCapture() }.disabled(!consent)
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
                        if inbox.latest != nil {
                            Button("Play latest clip") { inbox.play() }
                            Button("Stop playback") { inbox.stop() }
                        }
                    }
                }
            }
            .navigationTitle("Pendant")
            .onChange(of: bridge.connected) { consent = false }
            .onDisappear { inbox.stop() }
            .confirmationDialog("Import new recordings automatically?", isPresented: $confirmingAutomatic,
                                titleVisibility: .visible) {
                Button("Everyone agrees · start automatic import") { bridge.setAutomatic(true) }
            } message: {
                Text("Only enable this with permission for future conversations. The iPhone skips the current recording boundary and copies later audio. This leaves pendant storage in use.")
            }
            .confirmationDialog("Release saved history from the pendant?", isPresented: $confirming, titleVisibility: .visible) {
                Button("I verified the clip · transfer history", role: .destructive) {
                    inbox.stop()
                    bridge.drain()
                }
            } message: {
                Text("This includes existing offline conversations. Only proceed with permission for all of them. Verified local saves free space on the pendant before iCloud sync.")
            }
        }
    }
}
