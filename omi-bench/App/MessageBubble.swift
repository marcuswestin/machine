import SwiftUI

struct MessageBubble: View {
    let text: String
    let participant: Int?
    let name: String
    let source: SourceRange
    var timestamp: BrowseIndex.Timestamp?
    var compact = false
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.colorScheme) private var scheme

    private var alignment: Alignment {
        guard let participant else { return .center }
        return participant.isMultiple(of: 2) ? .trailing : .leading
    }

    private var fill: Color {
        guard let participant else { return Color(uiColor: .systemGray5) }
        let palette: [Color] = [.blue, .green, .purple, .orange, .teal, .pink, .indigo, .yellow]
        let index = Int(participant.magnitude % UInt(palette.count))
        return palette[index].opacity(scheme == .dark ? 0.32 : 0.17)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("\(Text(name).bold()) · \(Text(context).foregroundColor(.secondary))")
                .font(.caption)
            Text(text)
                .font(compact ? .subheadline : .body)
                .lineLimit(compact ? 2 : nil)
        }
        .foregroundStyle(.primary)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, 12)
        .padding(.vertical, compact ? 6 : 9)
        .background(BubbleShape(alignment: alignment).fill(fill))
        .padding(.horizontal, 6)
        .padding(alignment == .trailing ? .leading : .trailing,
                 participant == nil || typeSize.isAccessibilitySize ? 0 : 30)
        .frame(maxWidth: .infinity, alignment: alignment)
        .accessibilityElement(children: .combine)
    }

    private var context: String {
        let duration = String(format: "%.1f s", source.end - source.start)
        guard let timestamp else { return duration }
        let time = timestamp.date.formatted(date: .omitted, time: .standard)
        return duration + " · " + time
    }
}

private struct BubbleShape: Shape {
    let alignment: Alignment

    func path(in rect: CGRect) -> Path {
        var path = RoundedRectangle(cornerRadius: 15).path(in: rect)
        guard alignment != .center else { return path }

        // Draw the tail at the lower right, then mirror it for leading bubbles.
        let x = rect.maxX
        let y = rect.maxY
        path.move(to: CGPoint(x: x, y: y - 15))
        path.addQuadCurve(to: CGPoint(x: x + 6, y: y), control: CGPoint(x: x, y: y - 3))
        path.addQuadCurve(to: CGPoint(x: x - 15, y: y), control: CGPoint(x: x - 2, y: y))
        path.closeSubpath()
        if alignment == .leading {
            return path.applying(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * rect.midX, ty: 0))
        }
        return path
    }
}
