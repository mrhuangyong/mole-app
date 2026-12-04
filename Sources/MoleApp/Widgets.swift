import SwiftUI
import MoleKit

/// Simple line sparkline with a soft gradient fill.
struct Sparkline: View {
    var values: [Double]
    var lineColor: Color = .white
    var fillColor: Color = .white.opacity(0.12)

    var body: some View {
        Canvas { context, size in
            guard values.count > 1 else { return }
            let maxV = max(values.max() ?? 1, 0.001)
            let minV: Double = 0
            let points: [CGPoint] = values.enumerated().map { idx, v in
                let x = size.width * CGFloat(idx) / CGFloat(values.count - 1)
                let y = size.height * (1 - CGFloat((v - minV) / (maxV - minV)))
                return CGPoint(x: x, y: y)
            }
            var path = Path()
            path.addLines(points)
            var fillPath = path
            fillPath.addLine(to: CGPoint(x: size.width, y: size.height))
            fillPath.addLine(to: CGPoint(x: 0, y: size.height))
            fillPath.closeSubpath()
            context.fill(fillPath, with: .color(fillColor))
            context.stroke(path, with: .color(lineColor), lineWidth: 1.5)
        }
    }
}

/// Per-core CPU bars (blue for busy, green for idle, like the reference).
struct CoreBars: View {
    var values: [Double]

    var body: some View {
        Canvas { context, size in
            guard !values.isEmpty else { return }
            let gap: CGFloat = 3
            let barWidth = max((size.width - gap * CGFloat(values.count - 1)) / CGFloat(values.count), 2)
            for (idx, v) in values.enumerated() {
                let height = max(size.height * CGFloat(min(v, 100) / 100), 2)
                let x = CGFloat(idx) * (barWidth + gap)
                let rect = CGRect(x: x, y: size.height - height, width: barWidth, height: height)
                let color = v > 50 ? Color(red: 0.35, green: 0.55, blue: 0.95) : Color(red: 0.35, green: 0.75, blue: 0.55)
                context.fill(Path(roundedRect: rect, cornerRadius: 2), with: .color(color))
            }
        }
    }
}

struct Chip: View {
    var text: String
    var color: Color = .white.opacity(0.6)

    var body: some View {
        Text(text)
            .font(.system(size: 11, weight: .medium))
            .foregroundStyle(color)
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(0.08)))
    }
}

struct StatCard<Content: View>: View {
    var title: String
    var icon: String
    var chip: String?
    var chipColor: Color = .white.opacity(0.6)
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                HStack(spacing: 5) {
                    Text(icon).font(.system(size: 12))
                    Text(title)
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.75))
                }
                Spacer()
                if let chip {
                    Chip(text: chip, color: chipColor)
                }
            }
            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .card()
    }
}

struct BigValue: View {
    var value: String
    var unit: String?
    var color: Color = .white

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 4) {
            Text(value)
                .font(.system(size: 34, weight: .bold, design: .rounded))
                .foregroundStyle(color)
            if let unit {
                Text(unit)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(.white.opacity(0.55))
            }
        }
    }
}

struct ProgressBar: View {
    var fraction: Double
    var tint: Color = Color(red: 0.95, green: 0.75, blue: 0.35)

    var body: some View {
        GeometryReader { geo in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.12))
                Capsule()
                    .fill(tint)
                    .frame(width: geo.size.width * CGFloat(max(0, min(1, fraction))))
            }
        }
        .frame(height: 8)
    }
}

/// White pill action button used on hero screens.
struct HeroButton: View {
    var title: String
    var action: () -> Void
    var disabled: Bool = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 15, weight: .semibold))
                .foregroundStyle(Color.black.opacity(0.85))
                .padding(.horizontal, 44)
                .padding(.vertical, 13)
                .background(Capsule().fill(Color.white))
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .opacity(disabled ? 0.5 : 1)
    }
}