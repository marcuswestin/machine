import SwiftUI

struct ProcessingStatus: View {
    @ObservedObject var processing: Processing
    @ObservedObject private var bridge: OmiBridge
    @ObservedObject private var bench: Bench
    @ObservedObject private var inbox: ClipInbox
    @AppStorage("autoSince") private var since = 0.0
    @AppStorage("backfillThrough") private var backfill = 0.0
    @State private var pairingCode = ""
    @State private var invalidCode = false

    private var refreshStatus: String {
        switch UIApplication.shared.backgroundRefreshStatus {
        case .available: "Available"
        case .denied: "Off in Settings"
        case .restricted: "Restricted"
        @unknown default: "Unknown"
        }
    }

    init(processing: Processing) {
        self.processing = processing
        bridge = processing.pendant.bridge
        bench = processing.bench
        inbox = processing.pendant.inbox
    }

    var body: some View {
        let archive = processing.archive
        let items = archive.items.filter { !$0.clip.source.hasPrefix("Synthetic · ") }
        let waiting = items.filter { $0.runs.isEmpty }
        let failed = items.filter { $0.run == nil && !$0.runs.isEmpty }
        let transcribed = items.count - waiting.count - failed.count
        let queued = processing.queuedIDs
        let queuedItems = items.filter { queued.contains($0.id) }
        List {
            Section("Mac transcription") {
                if processing.paired {
                    LabeledContent("Mac", value: processing.macStatus)
                    Button("Disconnect Mac", role: .destructive) { processing.pairMac(nil) }
                } else {
                    Label("Pair your Mac", systemImage: "laptopcomputer")
                        .font(.headline).foregroundStyle(.teal)
                    Text("Open Omi Bench on your Mac and choose Show code or Copy code. Use the same Wi-Fi on both devices.")
                        .font(.subheadline)
                    SecureField("Pairing code", text: $pairingCode)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .disabled(processing.pairing)
                    Button("Pair Mac") {
                        let code = UUID(uuidString: pairingCode.trimmingCharacters(in: .whitespacesAndNewlines))
                        invalidCode = code == nil
                        if let code { processing.pairMac(code.uuidString) }
                    }.disabled(pairingCode.isEmpty || processing.pairing)
                    if processing.pairing { ProgressView("Checking connection…") }
                    if invalidCode { Text("Enter the full pairing code.").foregroundStyle(.orange) }
                    else if let issue = processing.pairingIssue { Text(issue).foregroundStyle(.orange) }
                }
            }
            Section("Pendant") {
                Label(bridge.status, systemImage: bridge.connected ? "link" : "antenna.radiowaves.left.and.right")
                LabeledContent("Automatic import", value: bridge.automatic ? "On" : "Off")
                if let date = archive.latestCapture {
                    LabeledContent("Latest captured audio", value: date.formatted(date: .abbreviated, time: .shortened))
                }
                if bridge.automatic {
                    if let records = bridge.pendingRecords {
                        let bytes = records * UInt64(RingInfo.bytes)
                        LabeledContent("Pending import") {
                            Text("\(records) records · \(bytes) bytes")
                        }
                        if records > 0 && !processing.catchingUp {
                            Button("Import backlog", systemImage: "arrow.down.circle") { processing.startCatchUp() }
                        }
                    } else {
                        LabeledContent("Pending import", value: "Unknown")
                    }
                }
                if processing.catchingUp {
                    Button("Stop catch-up", systemImage: "stop.circle") { processing.stopCatchUp() }
                }
                LabeledContent("Storage", value: bridge.storage.isEmpty ? "Unknown" : bridge.storage)
                if let message = inbox.message { Text(message).font(.footnote) }
            }
            Section("Background") {
                LabeledContent("Background App Refresh", value: refreshStatus)
                if let date = processing.lastBackgroundImport {
                    LabeledContent("Last background import", value: date.formatted(date: .abbreviated, time: .shortened))
                }
                if let date = processing.lastBackgroundSync {
                    LabeledContent("Last iCloud check", value: date.formatted(date: .abbreviated, time: .shortened))
                }
                if bridge.releaseBackedUp {
                    Text(bridge.releaseStatus).font(.footnote).foregroundStyle(.secondary)
                }
                if let issue = processing.backgroundIssue {
                    Text(issue).font(.footnote).foregroundStyle(.orange)
                }
                Text("iOS schedules import checks. Transcription and analysis can run while charging.")
                    .font(.footnote).foregroundStyle(.secondary)
                SyncHistory(root: processing.store.root)
            }
            Section("On this iPhone") {
                LabeledContent("Saved recordings", value: items.count.formatted())
                if !items.isEmpty {
                    ProgressView(value: Double(transcribed), total: Double(items.count)) {
                        Text("Transcribed")
                    } currentValueLabel: {
                        Text("\(transcribed) of \(items.count)")
                    }
                }
                LabeledContent("Awaiting first run", value: waiting.count.formatted())
                LabeledContent("Failed", value: failed.count.formatted())
            }
            Section("Processing queue") {
                if let work = bench.work {
                    HStack { ProgressView(); Text(work) }
                }
                LabeledContent("Queued for transcription", value: queued.count.formatted())
                ForEach(["Monologue", "Comment"], id: \.self) { source in
                    let count = queuedItems.filter { $0.clip.source == source }.count
                    if count > 0 {
                        LabeledContent(source == "Monologue" ? "Monologues queued" : "Comments queued",
                                       value: count.formatted())
                    }
                }
                LabeledContent("Transcribe new pendant clips", value: since > 0 ? "On" : "Off")
                if backfill > 0 { Text("Processing saved recordings") }
                if let issue = bench.issue { Text(issue).foregroundStyle(.red) }
            }
            Section("Current") {
                currentStatus(archive, items: items)
            }
            if !failed.isEmpty {
                Section("Failed recordings") {
                    ForEach(failed) { item in
                        VStack(alignment: .leading, spacing: 8) {
                            RecordingRow(item: item, sync: nil,
                                         groups: archive.groups)
                            if let failure = item.runs.first?.failure {
                                Text(failure).font(.footnote).foregroundStyle(.secondary)
                            }
                            Button("Retry with Parakeet", systemImage: "arrow.clockwise") {
                                Task { await processing.retryTranscription(item.id) }
                            }
                            .buttonStyle(.borderless)
                            .disabled(queued.contains(item.id) || bench.work != nil)
                        }
                    }
                }
            }
        }
        .monospacedDigit()
        .onChange(of: processing.paired) { pairingCode = ""; invalidCode = false }
        .navigationTitle("Processing status")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder
    private func currentStatus(_ archive: Archive, items: [Conversation]) -> some View {
        let ids = Set(archive.current.map(\.recordingID))
        let open = items.filter { ids.contains($0.id) }
        let spans = archive.spans.filter { ids.contains($0.source.recordingID) }
        if ids.isEmpty {
            Text("No open audio")
        } else {
            LabeledContent("Open recordings", value: ids.count.formatted())
            LabeledContent("Separate stretches", value: archive.stretches.count.formatted())
            if open.contains(where: { $0.runs.isEmpty }) {
                Text("Some audio is waiting for transcription.")
            }
            if open.contains(where: { $0.run == nil && !$0.runs.isEmpty }) {
                Text("Some audio has no successful transcript. Review the failed recordings below.")
            }
            if spans.contains(where: { $0.position == nil }) {
                Text("Audio without a pendant sequence stays separate. A mute or pause can’t establish its end.")
            }
            if spans.contains(where: { $0.continuity == .gap || $0.continuity == .overlap }) {
                Text("Gaps or overlaps interrupt the capture timeline.")
            }
            if spans.contains(where: { $0.position != nil }) {
                if !bridge.automatic || !bridge.connected {
                    Text("A fresh pendant check requires a connection and automatic import.")
                } else if let records = bridge.pendingRecords, records > 0 {
                    Text("The phone needs to catch up with the pendant before it can confirm a pause or mute.")
                }
                Text("Grouping needs clear speaker evidence and a verified boundary, such as a pause or confirmed mute.")
            }
        }
    }
}

private struct SyncHistory: View {
    let root: URL
    @State private var expanded = false
    @State private var entries: [SyncLog.Entry]?
    @State private var refresh = 0

    var body: some View {
        DisclosureGroup("Sync history", isExpanded: $expanded) {
            Button("Refresh history", systemImage: "arrow.clockwise") { refresh += 1 }
            if let entries {
                if entries.isEmpty {
                    Text("No sync events recorded on this iPhone.")
                        .foregroundStyle(.secondary)
                }
                ForEach(entries) { entry in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(entry.event.title)
                        Text(details(for: entry))
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            } else {
                ProgressView()
            }
        }
        .task(id: expanded ? refresh : nil) {
            guard expanded else { return }
            let log = SyncLog(root: root)
            let recent = await Task.detached(priority: .utility) { log.recent() }.value
            if !Task.isCancelled { entries = recent }
        }
    }

    private func details(for entry: SyncLog.Entry) -> String {
        var details = [
            entry.date.formatted(date: .abbreviated, time: .standard),
            entry.background ? "Background" : "Foreground"
        ]
        let count = entry.records.formatted()
        if entry.event == .staged {
            details.append(entry.records == 1 ? "\(count) file" : "\(count) files")
        } else if entry.event != .clipSaved && entry.records > 0 {
            details.append(entry.records == 1 ? "\(count) record" : "\(count) records")
        }
        if let pending = entry.pending {
            details.append("\(pending.formatted()) pending")
        }
        if let head = entry.head {
            details.append("Read position \(head.formatted())")
        }
        return details.joined(separator: " · ")
    }
}

private extension SyncLog.Event {
    var title: String {
        switch self {
        case .launch: "App launched"
        case .foreground: "App entered foreground"
        case .background: "App entered background"
        case .refreshRequested: "Requested background refresh"
        case .processingRequested: "Requested background processing"
        case .refreshPending: "Refresh already scheduled"
        case .processingPending: "Processing already scheduled"
        case .scheduleFailed: "Scheduling failed"
        case .refreshWake: "Background refresh started"
        case .processingWake: "Background processing started"
        case .continuedWake: "Backlog import started"
        case .handoff: "Import continued in background"
        case .connected: "Pendant connected"
        case .disconnected: "Pendant disconnected"
        case .restored: "Bluetooth state restored"
        case .busy: "Unexpected Bluetooth packets received"
        case .quiet: "Bluetooth traffic cleared"
        case .passStarted: "Import check started"
        case .passFinished: "Import check finished"
        case .passFailed: "Import check failed"
        case .recordsSaved: "Records saved"
        case .clipSaved: "Clip saved"
        case .saveFailed: "Save failed"
        case .staged: "Staged for iCloud"
        case .latestSaved: "Latest audio saved"
        case .historySaved: "Older audio saved"
        case .backupCheck: "Checking iCloud backup"
        case .backupTimeout: "Backup check timed out. Imports continue."
        case .backupWaiting: "Waiting for iCloud backup"
        case .backupMismatch: "iCloud backup mismatch"
        case .releaseRequested: "Requested pendant space release"
        case .releaseVerified: "Pendant space freed and verified"
        case .releaseFailed: "Couldn’t verify pendant release"
        case .storageFull: "Pendant storage alert"
        case .storageAcknowledged: "Full storage alert acknowledged"
        case .wakeFinished: "Background task finished"
        case .wakeFailed: "Background task failed"
        case .expired: "Background time expired"
        case .skipped: "Sync skipped"
        case .cancelled: "Sync cancelled"
        }
    }
}
