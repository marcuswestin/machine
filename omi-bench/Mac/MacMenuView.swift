import SwiftUI
import UniformTypeIdentifiers

struct MacMenuView: View {
    @ObservedObject var worker: MacWorker
    var inMenu = false
    @Environment(\.openWindow) private var openWindow
    @State private var showingFolder = false
    @State private var nearbyPhone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !worker.paired {
                VStack(alignment: .leading, spacing: 10) {
                    Label(nearbyPhone ? "iPhone found · Pair now" : "Pair your iPhone", systemImage: "iphone.and.arrow.forward")
                        .font(.title2.bold())
                    Text("Tap the Mac icon in Omi Bench on your iPhone and enter this code.")
                        .fixedSize(horizontal: false, vertical: true)
                    pairingCode
                }
                .padding(16)
                .background(Color.teal.opacity(0.18), in: .rect(cornerRadius: 14))
            }
            HStack {
                Label(worker.state, systemImage: "waveform")
                    .font(inMenu ? .headline : .title2)
                    .foregroundStyle(.primary)
                Spacer()
                if inMenu {
                    Button("Open status") {
                        openWindow(id: "status")
                        NSApp.activate()
                    }
                }
            }
            if !worker.detail.isEmpty { Text(worker.detail).foregroundStyle(.secondary) }
            Divider()
            statusRow("Transcription model", worker.modelStatus)
            if !inMenu {
                Toggle("Process the iCloud backlog", isOn: $worker.processesBacklog)
            }
            statusRow("Waiting in iCloud", worker.pending.formatted())
            if let last = worker.lastChecked {
                statusRow("Last iCloud check", last.formatted(date: .omitted, time: .standard))
            }
            statusRow("Processed this session", worker.processed.formatted())
            statusRow("iCloud folder", worker.folder?.lastPathComponent ?? "Choose a folder")
            Divider()
            if worker.paired {
                Label("iPhone paired", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                Divider()
            }
            HStack {
                Button("Open iCloud folder") {
                    if let folder = worker.folder { NSWorkspace.shared.open(folder) }
                }
                .disabled(worker.folder == nil)
                Button("Choose iCloud folder…") { showingFolder = true }
            }
            HStack {
                if worker.modelStatus.hasSuffix("required") {
                    Button("Install model") { worker.installModel() }
                }
                Spacer()
                if inMenu { Button("Quit Omi Bench") { NSApp.terminate(nil) } }
            }
        }
        .padding(inMenu ? 14 : 24)
        .frame(width: inMenu ? 340 : 440)
        .task(id: worker.paired) {
            guard !worker.paired, !inMenu else { return }
            for await found in MacPairingDiscovery.nearby(phone: false) {
                nearbyPhone = found
            }
            nearbyPhone = false
        }
        .fileImporter(isPresented: $showingFolder, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { worker.chooseFolder(url) }
        }
    }

    private func statusRow(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit()
        }
    }

    private var pairingCode: some View {
        Text(worker.pairingCode.prefix(3) + " " + worker.pairingCode.suffix(3))
            .font(.system(size: 36, weight: .semibold, design: .monospaced))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity)
    }
}
