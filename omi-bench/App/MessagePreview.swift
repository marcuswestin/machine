import SwiftUI

struct MessagePreview<MomentRow: View>: View {
    let preview: BrowseIndex.Preview
    let play: (SourceRange) -> Void
    @ViewBuilder let moment: (BrowseIndex.Entry) -> MomentRow
    @EnvironmentObject private var recorder: PhoneRecorder
    @EnvironmentObject private var playback: RangePlayback

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(preview.items.indices, id: \.self) { index in
                switch preview.items[index] {
                case .message(let message, let time):
                    let playing = playback.active == [message.source]
                    Button {
                        play(message.source)
                    } label: {
                        MessageBubble(text: message.text, participant: message.participant, name: message.name,
                                      source: message.source, timestamp: time, compact: true)
                            .opacity(playing ? 0.65 : 1)
                    }
                    .buttonStyle(.borderless)
                    .tint(.primary)
                    .disabled(recorder.state != .idle)
                    .accessibilityHint(playing ? "Stop playback" : "Play this message")
                case .moment(let entry):
                    moment(entry)
                }
            }
            if preview.hiddenMessages > 0 {
                Text("\(preview.hiddenMessages) more").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

extension MessagePreview where MomentRow == EmptyView {
    init(preview: BrowseIndex.Preview, play: @escaping (SourceRange) -> Void) {
        self.init(preview: preview, play: play) { _ in EmptyView() }
    }
}
