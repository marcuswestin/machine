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
        Window("Omi Bench", id: "status") {
            MacStatusView(worker: worker)
        }
        .defaultLaunchBehavior(.presented)
        .windowResizability(.contentSize)

        MenuBarExtra {
            MacMenuView(worker: worker, inMenu: true)
        } label: {
            MacMenuIcon(worker: worker)
        }
        .menuBarExtraStyle(.window)
    }

}

private struct MacMenuIcon: View {
    @ObservedObject var worker: MacWorker
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let active = !reduceMotion && (worker.state.hasPrefix("Transcribing") || worker.modelStatus == "Downloading model…")
        TimelineView(.animation(minimumInterval: 0.15, paused: !active)) { context in
            let phase = active ? Int(context.date.timeIntervalSinceReferenceDate / 0.15) % Self.frames.count : 0
            Image(nsImage: Self.frames[phase]).accessibilityLabel("Omi Bench")
        }
    }

    // Keep the ring and five bars legible at menu size. A template follows
    // the menu bar's contrast on both light and dark backgrounds.
    private static let frames: [NSImage] = (0..<8).map { phase in
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            NSColor.black.set()
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            ring.lineWidth = 1.6
            ring.stroke()
            for (index, base) in [3.0, 6.0, 10.0, 6.0, 3.0].enumerated() {
                let wave = sin(Double(phase) * .pi / 4)
                let height = base + (index.isMultiple(of: 2) ? wave : -wave)
                let center = 4.5 + CGFloat(index) * 2.25
                let bar = NSRect(x: center - 0.8, y: 9 - height / 2, width: 1.6, height: height)
                NSBezierPath(roundedRect: bar, xRadius: 0.8, yRadius: 0.8).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }
}

private struct MacStatusView: View {
    @ObservedObject var worker: MacWorker
    @State private var selection = 0

    var body: some View {
        VStack(spacing: 0) {
            Picker("View", selection: $selection) {
                Text("Status").tag(0)
                Text("Activity log").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 24)
            .padding(.top, 18)
            .padding(.bottom, 10)

            if selection == 0 {
                MacMenuView(worker: worker)
            } else {
                MacActivityLog(worker: worker)
            }
        }
    }
}

private struct MacActivityLog: View {
    @ObservedObject var worker: MacWorker

    var body: some View {
        List(worker.activities.reversed()) { activity in
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(activity.date, format: .dateTime.hour().minute().second())
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 72, alignment: .leading)
                Text(activity.message)
                    .font(.body)
            }
            .padding(.vertical, 3)
        }
        .listStyle(.inset)
        .overlay {
            if worker.activities.isEmpty {
                ContentUnavailableView("No activity yet", systemImage: "clock")
            }
        }
    }
}
