import SwiftUI

// The target is chosen at touch-down. A cancelled gesture, leaving the view
// or a phone interruption must end the same recording as a normal release.
struct PhoneCapture: View {
    @ObservedObject var recorder: PhoneRecorder
    let group: SavedGroup?
    @GestureState private var held = false
    @State private var error: String?
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var title: String {
        switch recorder.state {
        case .idle: return group == nil ? "Hold for monologue" : "Hold to comment"
        case .requesting: return "Microphone access"
        case .recording: return "Release to save"
        case .saving: return "Saving…"
        }
    }

    var body: some View {
        let active = held || recorder.state == .recording
        VStack(spacing: 3) {
            Image(systemName: active ? "waveform" : group == nil ? "mic.fill" : "mic.badge.plus")
                .font(.title3.weight(.medium))
            Text(active ? "Release" : recorder.state == .saving ? "Saving" : "Hold")
                .font(.caption2.weight(.medium))
        }
            .foregroundStyle(active ? Color.white : Color.red.opacity(0.82))
            .frame(width: 64, height: 64)
            .glassEffect(.regular.tint(active ? Color(red: 0.80, green: 0.08, blue: 0.12) : .clear), in: .circle)
            .contentShape(.circle)
            .gesture(DragGesture(minimumDistance: 0).updating($held) { _, pressed, _ in
                pressed = true
            })
            .onChange(of: held) { _, pressed in
                if pressed { start() }
                else { recorder.stop() }
            }
            .onChange(of: recorder.state) { _, state in
                if state == .idle { error = recorder.issue }
            }
            .onChange(of: recorder.issue) { _, issue in
                if recorder.state == .idle { error = issue }
            }
            .onDisappear { recorder.stop() }
            .accessibilityIdentifier("phone.record")
            .accessibilityAddTraits(.isButton)
            .accessibilityLabel(voiceOver && active ? "Stop and save" : title)
            .accessibilityHint(voiceOver ? "Double tap to start or stop recording" : "Uses the iPhone microphone")
            .accessibilityAction {
                if recorder.state == .idle { start() }
                else { recorder.stop() }
            }
            .alert("iPhone microphone", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK") { error = nil }
            } message: { Text(error ?? "") }
    }

    private func start() {
        guard recorder.state == .idle else { return }
        recorder.start(group)
    }
}
