import SwiftUI
import UniformTypeIdentifiers

struct MacMenuView: View {
    @ObservedObject var worker: MacWorker
    @State private var showingFolder = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label("Omi Bench", systemImage: "waveform")
                .font(.headline)
            LabeledContent("Worker", value: worker.state)
            LabeledContent("Model", value: worker.modelStatus)
            LabeledContent("Pending iCloud", value: worker.pending.formatted())
            LabeledContent("Processed", value: worker.processed.formatted())
            Text(worker.folder?.lastPathComponent ?? "Choose a folder").font(.caption)
            if !worker.detail.isEmpty { Text(worker.detail).font(.caption).foregroundStyle(.secondary) }
            Divider()
            Text("Pairing code").font(.caption).foregroundStyle(.secondary)
            HStack {
                Text(worker.pairingSecret).textSelection(.enabled).font(.system(.caption, design: .monospaced))
                Button("Copy") { NSPasteboard.general.setString(worker.pairingSecret, forType: .string) }
            }
            Divider()
            Button(worker.modelStatus == "Installed" ? "Model installed" : "Install model") {
                worker.installModel()
            }.disabled(worker.modelStatus == "Installed")
            Button("Choose iCloud folder…") { showingFolder = true }
            Button("Quit Omi Bench") { NSApplication.shared.terminate(nil) }
        }
        .padding(14)
        .frame(width: 310)
        .fileImporter(isPresented: $showingFolder, allowedContentTypes: [.folder]) { result in
            if case let .success(url) = result { worker.chooseFolder(url) }
        }
    }
}
