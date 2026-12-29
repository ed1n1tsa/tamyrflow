#if TAMYRFLOW_BETA
import SwiftUI

enum HRVStyle {
    static let accent = Color(red: 0.24, green: 0.88, blue: 0.80)

    static func number(_ value: Double) -> String { "\(Int(value.rounded()))" }

    static func value(_ value: Double?) -> String {
        guard let value else { return "—" }
        return String(format: L10n.HRV.msFormat, Int(value.rounded()))
    }

    static func day(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = PulseFormatters.locale
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        return formatter.string(from: date)
    }

    static func clock(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    static func change(_ percent: Double) -> String {
        let arrow = percent < 0 ? "↓" : "↑"
        let size = abs(percent)
        if size < 0.05 { return "0%" }
        return "\(arrow) " + String(format: size < 1 ? "%.1f%%" : "%.0f%%", size)
    }
}

/// A heart with a rhythm line across it.
struct HRVIcon: View {
    var size: CGFloat = 48

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(
                    colors: [HRVStyle.accent.opacity(0.36), HRVStyle.accent.opacity(0.12)],
                    center: .center, startRadius: 2, endRadius: size * 0.55
                ))
            Image(systemName: "heart.fill")
                .font(.system(size: size * 0.46, weight: .semibold))
                .foregroundStyle(HRVStyle.accent)
                .shadow(color: HRVStyle.accent.opacity(0.45), radius: 6, y: 1)
            HRVRhythmShape()
                .stroke(Color(red: 0.02, green: 0.10, blue: 0.20), style: StrokeStyle(lineWidth: max(1.4, size * 0.04), lineCap: .round, lineJoin: .round))
                .frame(width: size * 0.36, height: size * 0.2)
                .offset(y: -size * 0.02)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

private struct HRVRhythmShape: Shape {
    func path(in rect: CGRect) -> Path {
        let points: [(CGFloat, CGFloat)] = [(0, 0.55), (0.2, 0.55), (0.3, 0.15), (0.42, 0.95), (0.52, 0.55), (0.66, 0.55), (0.74, 0.3), (0.84, 0.8), (0.92, 0.55), (1, 0.55)]
        var path = Path()
        for (index, point) in points.enumerated() {
            let p = CGPoint(x: rect.minX + rect.width * point.0, y: rect.minY + rect.height * point.1)
            if index == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }
}

/// Small line of real values placed by time. Gaps break the line.
struct HRVSparkline: View {
    let points: [HRVHistoryLogic.Point]

    var body: some View {
        Canvas { context, size in
            guard let first = points.first, let last = points.last, size.width > 1, size.height > 1 else { return }
            let values = points.map(\.value)
            let low = values.min() ?? 0
            let span = max((values.max() ?? 0) - low, 1)
            let duration = max(last.date.timeIntervalSince(first.date), 1)
            let pad: CGFloat = 4
            func place(_ point: HRVHistoryLogic.Point) -> CGPoint {
                let x = points.count == 1 ? size.width / 2 : pad + CGFloat(point.date.timeIntervalSince(first.date) / duration) * (size.width - pad * 2)
                let y = size.height - pad - CGFloat((point.value - low) / span) * (size.height - pad * 2)
                return CGPoint(x: x, y: y)
            }
            for segment in Dictionary(grouping: points, by: \.segment).values {
                let placed = segment.map(place)
                guard let start = placed.first, let end = placed.last else { continue }
                if placed.count == 1 {
                    context.fill(Path(ellipseIn: CGRect(x: start.x - 2, y: start.y - 2, width: 4, height: 4)), with: .color(HRVStyle.accent))
                    continue
                }
                var line = Path()
                line.addLines(placed)
                var fill = line
                fill.addLine(to: CGPoint(x: end.x, y: size.height))
                fill.addLine(to: CGPoint(x: start.x, y: size.height))
                fill.closeSubpath()
                context.fill(fill, with: .linearGradient(
                    Gradient(colors: [HRVStyle.accent.opacity(0.35), HRVStyle.accent.opacity(0.02)]),
                    startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)
                ))
                context.stroke(line, with: .color(HRVStyle.accent), style: StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
            }
            let end = place(last)
            context.fill(Path(ellipseIn: CGRect(x: end.x - 3, y: end.y - 3, width: 6, height: 6)), with: .color(HRVStyle.accent))
        }
        .accessibilityHidden(true)
    }
}

extension View {
    func hrvCard(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(LinearGradient(
                        colors: [
                            Color(red: 10 / 255, green: 28 / 255, blue: 56 / 255).opacity(0.92),
                            Color(red: 6 / 255, green: 20 / 255, blue: 42 / 255).opacity(0.88)
                        ],
                        startPoint: .topLeading, endPoint: .bottomTrailing
                    ))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(LinearGradient(
                                colors: [ProfileTheme.cardBorder.opacity(0.95), ProfileTheme.cardBorder.opacity(0.35)],
                                startPoint: .topLeading, endPoint: .bottomTrailing
                            ), lineWidth: 1)
                    )
            )
    }
}
#endif
