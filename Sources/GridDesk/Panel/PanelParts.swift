import GridDeskCore
import SwiftUI

/// Building blocks shared by the sections of the panel.
struct Card<Content: View>: View {
    var title: String?
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let title { Text(title).font(.system(size: 11, weight: .semibold)).foregroundStyle(.secondary) }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

struct SwitchRow: View {
    let title: String
    var detail: String?
    @Binding var isOn: Bool

    var body: some View {
        HStack {
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                if let detail { Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
            }
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn).toggleStyle(.switch).controlSize(.small).labelsHidden()
        }
    }
}

struct ValueRow: View {
    let title: String
    let value: String

    var body: some View {
        HStack {
            Text(title).foregroundStyle(.secondary)
            Spacer()
            Text(value).monospacedDigit().textSelection(.enabled)
        }
    }
}

/// Name, bar and percentage.
struct LoadBar: View {
    let title: String
    let share: Double
    let tint: Color

    var body: some View {
        HStack(spacing: 10) {
            Text(title).frame(width: 42, alignment: .leading)
            GeometryReader { area in
                ZStack(alignment: .leading) {
                    Capsule().fill(.quaternary)
                    Capsule().fill(tint).frame(width: max(5, area.size.width * min(1, max(0, share))))
                }
            }
            .frame(height: 5)
            Text(percent(share)).monospacedDigit().fontWeight(.medium).frame(width: 42, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(percent(share))
    }
}

/// "%18" in Turkish, "18%" in English.
func percent(_ share: Double) -> String { min(1, max(0, share)).formatted(.percent.precision(.fractionLength(0))) }

/// The last minute or two as a line; the newest value is at the right edge.
struct Sparkline: View {
    let lines: [(history: History, color: Color)]
    /// Value at the top edge.
    let top: Double

    var body: some View {
        Canvas { context, size in
            for line in lines {
                let values = line.history.values
                guard values.count > 1 else { continue }
                let step = size.width / CGFloat(line.history.capacity - 1)
                let points: [CGPoint] = values.enumerated().map { (i: Int, value: Double) -> CGPoint in
                    let age = CGFloat(values.count - 1 - i)
                    let share: Double = top > 0 ? min(1, max(0, value / top)) : 0
                    return CGPoint(x: size.width - age * step, y: size.height - 1 - (size.height - 2) * CGFloat(share))
                }
                var path = Path()
                path.addLines(points)
                var area = path
                area.addLine(to: CGPoint(x: points.last!.x, y: size.height))
                area.addLine(to: CGPoint(x: points.first!.x, y: size.height))
                area.closeSubpath()
                context.fill(area, with: .color(line.color.opacity(0.14)))
                context.stroke(path, with: .color(line.color), style: StrokeStyle(lineWidth: 1.5, lineJoin: .round))
            }
        }
        .frame(height: 34)
        .accessibilityHidden(true)
    }
}

struct AppRow: View {
    let app: AppLoad
    let value: String

    var body: some View {
        HStack(spacing: 7) {
            Image(nsImage: app.icon).resizable().frame(width: 16, height: 16)
            Text(app.name).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 6)
            Text(value).monospacedDigit().foregroundStyle(.secondary)
        }
        .font(.system(size: 12))
        .accessibilityElement(children: .combine)
    }
}

/// A line that explains a problem and, if there is one, the way out.
struct NoticeRow: View {
    let text: String
    var button: String?
    var action: () -> Void = {}

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
            VStack(alignment: .leading, spacing: 5) {
                Text(text).fixedSize(horizontal: false, vertical: true)
                if let button { Button(button, action: action).controlSize(.small) }
            }
            Spacer(minLength: 0)
        }
        .font(.system(size: 12))
    }
}
