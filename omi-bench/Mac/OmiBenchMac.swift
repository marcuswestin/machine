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
            MacMenuView(worker: worker)
        }
        .defaultLaunchBehavior(.presented)
        .windowResizability(.contentSize)

        MenuBarExtra {
            MacMenuView(worker: worker, inMenu: true)
        } label: {
            Image(nsImage: Self.menuIcon).accessibilityLabel("Omi Bench")
        }
        .menuBarExtraStyle(.window)
    }

    // Keep the ring and five bars legible at menu size. A template follows
    // the menu bar's contrast on both light and dark backgrounds.
    private static let menuIcon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { bounds in
            NSColor.black.set()
            let ring = NSBezierPath(ovalIn: bounds.insetBy(dx: 1, dy: 1))
            ring.lineWidth = 1.6
            ring.stroke()
            for (index, height) in [3.0, 6.0, 10.0, 6.0, 3.0].enumerated() {
                let center = 4.5 + CGFloat(index) * 2.25
                let bar = NSRect(x: center - 0.8, y: 9 - height / 2, width: 1.6, height: height)
                NSBezierPath(roundedRect: bar, xRadius: 0.8, yRadius: 0.8).fill()
            }
            return true
        }
        image.isTemplate = true
        return image
    }()
}
