import SwiftUI
import UniformTypeIdentifiers

struct MacMenuView: View {
    @ObservedObject var worker: MacWorker
    var inMenu = false
    @Environment(\.openWindow) private var openWindow
    @State private var showingFolder = false
    @State private var showCode = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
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
            HStack {
                Text("iPhone pairing code")
                Spacer()
                Button(showCode ? "Hide" : "Show") { showCode.toggle() }
                Button("Copy") { NSPasteboard.general.setString(worker.pairingSecret, forType: .string) }
            }
            if showCode {
                Text(worker.pairingSecret).textSelection(.enabled).font(.system(.caption, design: .monospaced))
            }
            Divider()
            HStack {
                if worker.modelStatus == "Download required" {
                    Button("Install model") { worker.installModel() }
                }
                Button("Choose iCloud folder…") { showingFolder = true }
                Spacer()
                if inMenu { Button("Quit Omi Bench") { NSApp.terminate(nil) } }
            }
        }
        .padding(inMenu ? 14 : 24)
        .frame(width: inMenu ? 340 : 440)
        .fileImporter(isPresented: $showingFolder, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { worker.chooseFolder(url) }
        }
    }
}
