import SwiftUI
import UniformTypeIdentifiers

struct MacMenuView: View {
    @ObservedObject var worker: MacWorker
    var inMenu = false
    @Environment(\.openWindow) private var openWindow
    @State private var showingFolder = false
    @State private var showCode = false
    @State private var nearbyPhone = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if !worker.paired {
                VStack(alignment: .leading, spacing: 10) {
                    Label(nearbyPhone ? "iPhone found · Pair now" : "Pair your iPhone", systemImage: "iphone.and.arrow.forward")
                        .font(.title2.bold())
                    Text("Connect both devices to the same Wi-Fi. On your iPhone, open Omi Bench, tap ••• → Processing status, then enter this code under Mac transcription.")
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
            LabeledContent("Transcription model", value: worker.modelStatus)
            LabeledContent("Waiting in iCloud", value: worker.pending.formatted())
            LabeledContent("Processed this session", value: worker.processed.formatted())
            LabeledContent("iCloud folder", value: worker.folder?.lastPathComponent ?? "Choose a folder")
            Divider()
            if worker.paired {
                Label("iPhone paired", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                pairingCode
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

    private var pairingCode: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Button(showCode ? "Hide code" : "Show code") { showCode.toggle() }
                    .buttonStyle(.borderedProminent)
                    .tint(.teal)
                Button("Copy code") { NSPasteboard.general.setString(worker.pairingSecret, forType: .string) }
            }
            if showCode {
                Text(worker.pairingSecret)
                    .textSelection(.enabled)
                    .font(.system(.body, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}
