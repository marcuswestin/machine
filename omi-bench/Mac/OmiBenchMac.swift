import SwiftUI

@main
struct OmiBenchMac: App {
    @StateObject private var worker: MacWorker

    init() {
        do {
            let worker = try MacWorker()
            _worker = StateObject(wrappedValue: worker)
            worker.start()
            if CommandLine.arguments.contains("--install-models") { worker.installModel() }
        }
        catch { fatalError("Unable to initialize Omi Bench: \(error)") }
    }

    var body: some Scene {
        MenuBarExtra("Omi Bench", systemImage: "waveform") {
            MacMenuView(worker: worker)
        }
        .menuBarExtraStyle(.window)
    }
}
