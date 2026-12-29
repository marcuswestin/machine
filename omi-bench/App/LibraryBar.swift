import SwiftUI
import UIKit

extension LibraryPage {
    var title: String {
        switch self {
        case .status: "Processing status"
        case .pendant: "Pendant"
        case .models: "Models"
        case .voices: "Remembered voices"
        case .mac: "Mac"
        case .actions: "Actions"
        }
    }
}

struct LibraryActions {
    let open: (LibraryPage) -> Void
    let updating: Bool
    let storage: () -> Void
    let importAudio: () -> Void
}

extension EnvironmentValues {
    @Entry var libraryActions: LibraryActions? = nil
}

struct LibraryToolbar: ToolbarContent {
    @EnvironmentObject private var processing: Processing
    @Environment(\.libraryActions) private var actions
    let back: () -> Void
    #if DEBUG
    @AppStorage("keepScreenAwake") private var keepScreenAwake = true
    #endif
    let title: String
    let showsBack: Bool

    var body: some ToolbarContent {
        if showsBack {
            ToolbarItem(placement: .topBarLeading) {
                Button("Back", systemImage: "chevron.backward", action: back)
                    .accessibilityLabel("Back from \(title)")
                    .accessibilityIdentifier("library.back")
            }
        }
        ToolbarItem(placement: .principal) {
            Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.75)
                .accessibilityAddTraits(.isHeader)
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            menu.offset(x: 8)
            PendantButton { actions?.open(.pendant) }
            Button { actions?.open(.mac) } label: {
                Image(systemName: processing.paired
                      ? "laptopcomputer"
                      : "laptopcomputer.trianglebadge.exclamationmark")
                    .font(.body.weight(.semibold))
                    .foregroundStyle(processing.paired ? Color.teal : Color.orange)
                    .frame(width: 28, height: 36)
                    .contentShape(Rectangle())
            }
            .accessibilityIdentifier("library.mac")
            .accessibilityLabel("Mac")
            .accessibilityValue(processing.paired ? processing.macStatus : "Pairing required")
            PendantMicButton()
        }
    }

    private var menu: some View {
        Menu {
            Button("Actions", systemImage: "bolt") { actions?.open(.actions) }
            Button("Processing status", systemImage: "list.bullet.clipboard") { actions?.open(.status) }
            Button("Models & automation", systemImage: "cpu") { actions?.open(.models) }
            Button("Remembered voices", systemImage: "person.wave.2") { actions?.open(.voices) }
            Button("Storage & iCloud", systemImage: "icloud") { actions?.storage() }
            Button("Import audio", systemImage: "plus.circle") { actions?.importAudio() }
            #if DEBUG
            Divider()
            Toggle("Keep screen awake", systemImage: "sun.max", isOn: $keepScreenAwake)
            #endif
        } label: {
            Label("Menu", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
                .foregroundStyle(.teal)
                .frame(width: 24, height: 36)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("library.menu")
    }
}

struct MacStatusView: View {
    @ObservedObject var processing: Processing
    @Binding var pairingPrompt: Bool
    @ObservedObject var bench: Bench

    private var connectionLabel: String {
        guard processing.paired else { return "Pairing required" }
        if let reachable = processing.macReachable {
            return reachable ? "Connected" : "Unavailable"
        }
        return processing.macStatus
    }

    var body: some View {
        List {
            Section("Connection") {
                Label(connectionLabel,
                      systemImage: processing.paired
                        ? (processing.macReachable == false ? "laptopcomputer.trianglebadge.exclamationmark" : "laptopcomputer")
                        : "laptopcomputer.trianglebadge.exclamationmark")
                    .foregroundStyle(processing.paired && processing.macReachable != false ? .teal : .orange)
                if processing.paired {
                    Button("Forget Mac", role: .destructive) {
                        processing.pairMac(nil)
                    }
                } else {
                    Button("Pair your Mac", systemImage: "laptopcomputer") { pairingPrompt = true }
                }
            }

            Section("Current work") {
                if let worker = processing.macWorker {
                    LabeledContent("Mac", value: worker.activity)
                    LabeledContent("Waiting in iCloud", value: worker.pending.formatted())
                }
                LabeledContent("Direct transfer", value: bench.work == "Transcribing on Mac" ? "In progress" : "Idle")
                if let last = processing.lastMacJob {
                    TimelineView(.periodic(from: .now, by: 1)) { context in
                        LabeledContent("Last Mac job", value: elapsedTime(since: last, now: context.date))
                    }
                }
            }

            Section("Completed work") {
                if processing.macTotalProcessed > 0 {
                    LabeledContent("Processed by Mac", value: processing.macTotalProcessed.formatted())
                }
                LabeledContent("Mac results on this iPhone", value: (processing.macJobsCompleted + processing.cloudRunsImported).formatted())
                LabeledContent("Received over Wi-Fi", value: processing.macJobsCompleted.formatted())
                LabeledContent("Imported from iCloud", value: processing.cloudRunsImported.formatted())
            }
        }
        .listStyle(.plain)
        .navigationTitle("Mac")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: processing.paired) {
            while !Task.isCancelled && processing.paired {
                await processing.checkMac()
                try? await Task.sleep(for: .seconds(8))
            }
        }
    }

    private func elapsedTime(since date: Date, now: Date) -> String {
        let seconds = max(0, Int(now.timeIntervalSince(date)))
        let components: DateComponents
        switch seconds {
        case 0: return "Just now"
        case 1..<10: components = DateComponents(second: -seconds)
        case 10..<60: components = DateComponents(second: -(seconds / 5 * 5))
        case 60..<3600: components = DateComponents(minute: -(seconds / 60))
        case 3600..<86400: components = DateComponents(hour: -(seconds / 3600))
        default: components = DateComponents(day: -(seconds / 86400))
        }
        return RelativeDateTimeFormatter().localizedString(from: components)
    }
}

private struct LibraryStatus: View {
    @Environment(\.libraryActions) private var actions
    @EnvironmentObject private var bridge: OmiBridge
    var work: String?
    var issue: String?
    var lowStorage = false
    @State private var bookmarkSaved = false

    var body: some View {
        status
        .onChange(of: bridge.savedBookmarkID) { _, id in
            guard id != nil else { return }
            bookmarkSaved = true
            Task {
                try? await Task.sleep(for: .seconds(2))
                if bridge.savedBookmarkID == id { bookmarkSaved = false }
            }
        }
    }

    @ViewBuilder private var status: some View {
        if bridge.fullAlertPending || bridge.batteryAlertPending || bookmarkSaved || actions?.updating == true || !bridge.warning.isEmpty ||
            work != nil || issue != nil || lowStorage {
            VStack(spacing: 5) {
                if bridge.fullAlertPending {
                    Button("Acknowledge pendant storage alert", systemImage: "exclamationmark.triangle.fill") {
                        bridge.acknowledgeFullAlert()
                    }.foregroundStyle(.orange)
                }
                if bridge.batteryAlertPending {
                    Button("Acknowledge low battery", systemImage: "battery.25percent") {
                        bridge.acknowledgeBatteryAlert()
                    }.foregroundStyle(.orange)
                }
                if bookmarkSaved { Label("Bookmark saved", systemImage: "bookmark.fill").foregroundStyle(.teal) }
                if actions?.updating == true {
                    ProgressView("Updating library…")
                        .controlSize(.small)
                        .foregroundStyle(.secondary)
                }
                if let work { Label(work, systemImage: "waveform") }
                if let issue { Text(issue).foregroundStyle(.orange) }
                if !bridge.warning.isEmpty && !bridge.fullAlertPending {
                    Text(bridge.warning).foregroundStyle(.orange)
                }
                if lowStorage {
                    Label("Low iPhone storage", systemImage: "externaldrive.badge.exclamationmark")
                        .foregroundStyle(.orange)
                }
            }
            .font(.footnote)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 16)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(.bar)
            .accessibilityIdentifier("library.status")
        }
    }
}

private struct PendantButton: View {
    @EnvironmentObject private var bridge: OmiBridge
    let open: () -> Void

    private var tint: Color {
        guard let charge = bridge.charge else { return .teal }
        if charge < 10 { return .red }
        if charge < 17 { return .orange }
        if charge < 25 { return Color(red: 0.80, green: 0.65, blue: 0.20) }
        return .teal
    }

    private var batteryStatus: String {
        let level = bridge.charge.map { "Battery \($0) percent" }
            ?? (bridge.connected ? "Battery unavailable" : "Disconnected")
        return bridge.charging == true ? level + ", charging" : level
    }

    var body: some View {
        Button(action: open) {
            VStack(alignment: .center, spacing: 1) {
                ZStack {
                    Circle().strokeBorder(lineWidth: 1.5)
                    if bridge.charging == true {
                        Image(systemName: "bolt.fill").font(.system(size: 8, weight: .semibold))
                    } else {
                        Circle().frame(width: 3.5, height: 3.5)
                    }
                }
                .frame(width: 15, height: 15)
                Text(bridge.charge.map { "\($0)%" } ?? "–")
                    .font(.system(size: 9, weight: .semibold))
                    .monospacedDigit()
                    .fixedSize()
            }
            .foregroundStyle(tint)
            .frame(width: 26, height: 36)
            .contentShape(Rectangle())
        }
        .accessibilityIdentifier("library.pendant")
        .accessibilityLabel("Pendant")
        .accessibilityValue(batteryStatus)
    }
}

// A List's scroll view can consume swipes before a SwiftUI gesture sees them.
// Install one observer on the window while this destination is visible.
private struct BackSwipe: UIViewRepresentable {
    let back: () -> Void

    final class Observer: UIView, UIGestureRecognizerDelegate {
        var back: (() -> Void)?
        private lazy var pan = UIPanGestureRecognizer(target: self, action: #selector(swiped))
        private var startedAtLeftEdge = false

        override func didMoveToWindow() {
            super.didMoveToWindow()
            pan.view?.removeGestureRecognizer(pan)
            guard let window else { return }
            pan.delegate = self
            pan.maximumNumberOfTouches = 1
            pan.cancelsTouchesInView = false
            window.addGestureRecognizer(pan)
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                               shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
            true
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
            // A pan begins after the finger has already moved. Check the initial touch.
            startedAtLeftEdge = touch.location(in: window).x <= 32
            return true
        }

        @objc private func swiped() {
            guard pan.state == .ended else { return }
            let delta = pan.translation(in: window)
            guard abs(delta.x) >= 65, abs(delta.x) > abs(delta.y) * 1.5 else { return }
            guard delta.x < 0 || startedAtLeftEdge else { return }
            back?()
        }
    }

    func makeUIView(context: Context) -> Observer { Observer() }

    func updateUIView(_ view: Observer, context: Context) {
        view.back = back
    }
}

private struct LibraryNavigation: ViewModifier {
    let title: String
    let showsBack: Bool
    let work: String?
    let issue: String?
    let lowStorage: Bool
    @Environment(\.dismiss) private var dismiss
    @State private var visible = false

    func body(content: Content) -> some View {
        content.toolbar { LibraryToolbar(back: back, title: title, showsBack: showsBack) }
            .safeAreaInset(edge: .top, spacing: 0) {
                LibraryStatus(work: work, issue: issue, lowStorage: lowStorage)
            }
            .navigationBarTitleDisplayMode(.inline)
            .navigationBarBackButtonHidden(showsBack)
            .toolbar(.hidden, for: .tabBar)
            .background {
                if showsBack && visible {
                    BackSwipe(back: back).allowsHitTesting(false)
                }
            }
            .onAppear { visible = true }
            .onDisappear { visible = false }
    }

    private func back() {
        dismiss()
    }
}

extension View {
    func libraryToolbar(_ title: String, showsBack: Bool = true, work: String? = nil,
                        issue: String? = nil, lowStorage: Bool = false) -> some View {
        modifier(LibraryNavigation(title: title, showsBack: showsBack, work: work,
                                   issue: issue, lowStorage: lowStorage))
    }
}

struct LibraryBar: View {
    @Binding var tab: Int
    @ObservedObject var processing: Processing
    var reselect: (Int) -> Void = { _ in }

    var body: some View {
        GlassEffectContainer(spacing: 10) {
            HStack(spacing: 10) {
                HStack(spacing: 0) {
                    item("Current", icon: "waveform.circle", index: LibraryLocation.current)
                    item("History", icon: "clock", index: 0)
                    item("Search", icon: "magnifyingglass", index: 1)
                    item("Recordings", icon: "waveform", index: 2)
                }
                .padding(5)
                .glassEffect(.regular, in: .capsule)
                PhoneCapture(recorder: processing.phoneRecorder, group: processing.visibleGroup)
            }
            .padding(.horizontal, 21)
            .padding(.top, 6)
            .padding(.bottom, -5)
        }
    }

    private func item(_ title: String, icon: String, index: Int) -> some View {
        Button {
            if tab == index {
                if index != 1 { reselect(index) }
                return
            }
            processing.phoneRecorder.stop()
            tab = index
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.title3.weight(.regular))
                Text(title).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.8)
            }
            .frame(maxWidth: .infinity, minHeight: 54)
            .foregroundStyle(tab == index ? Color.teal : Color.primary)
            .background(tab == index ? Color.primary.opacity(0.07) : Color.clear, in: .capsule)
            .contentShape(.capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .accessibilityAddTraits(tab == index ? .isSelected : [])
        .accessibilityIdentifier("library.tab.\(index)")
    }
}

struct LatestList<Content: View>: View {
    let request: Int
    let newest: AnyHashable?
    let last: AnyHashable?
    let content: Content
    @State private var handled = 0

    init(request: Int, newest: AnyHashable?, last: AnyHashable? = nil, @ViewBuilder content: () -> Content) {
        self.request = request
        self.newest = newest
        self.last = last
        self.content = content()
    }

    var body: some View {
        ScrollViewReader { proxy in
            content
                #if DEBUG && targetEnvironment(simulator)
                .task(id: last) {
                    guard GroupFixture.enabled, GroupFixture.screen == "recordings-scroll",
                          let id = last?.base as? UUID else { return }
                    try? await Task.sleep(for: .milliseconds(250))
                    guard !Task.isCancelled else { return }
                    proxy.scrollTo(id, anchor: .bottom)
                }
                #endif
                .task(id: request) {
                    guard request != handled, let newest else { return }
                    await Task.yield()
                    guard !Task.isCancelled else { return }
                    handled = request
                    withAnimation { proxy.scrollTo(newest, anchor: .top) }
                }
        }
    }
}
