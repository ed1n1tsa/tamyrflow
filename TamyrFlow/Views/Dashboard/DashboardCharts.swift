#if TAMYRFLOW_BETA
import SwiftUI
import UIKit

struct DashboardSparkline: View {
    let values: [Double]
    var secondary: [Double] = []
    let color: Color
    var secondaryColor: Color = .clear

    var body: some View {
        GeometryReader { geo in
            let all = values + secondary
            let minV = all.min() ?? 0
            let maxV = all.max() ?? 1
            let span = max(maxV - minV, 0.001)
            ZStack {
                line(values, in: geo.size, minV: minV, span: span, color: color, fill: true)
                if !secondary.isEmpty {
                    line(secondary, in: geo.size, minV: minV, span: span, color: secondaryColor, fill: false)
                }
            }
        }
    }

    private func line(_ values: [Double], in size: CGSize, minV: Double, span: Double, color: Color, fill: Bool) -> some View {
        let points = values.enumerated().map { index, value -> CGPoint in
            let x = values.count == 1 ? size.width / 2 : size.width * CGFloat(index) / CGFloat(max(values.count - 1, 1))
            let y = size.height - CGFloat((value - minV) / span) * size.height
            return CGPoint(x: x, y: y)
        }
        return ZStack {
            if fill, points.count > 1 {
                Path { path in
                    path.move(to: CGPoint(x: points[0].x, y: size.height))
                    for point in points { path.addLine(to: point) }
                    path.addLine(to: CGPoint(x: points[points.count - 1].x, y: size.height))
                    path.closeSubpath()
                }
                .fill(LinearGradient(colors: [color.opacity(0.28), color.opacity(0)], startPoint: .top, endPoint: .bottom))
            }
            Path { path in
                guard let first = points.first else { return }
                path.move(to: first)
                for point in points.dropFirst() { path.addLine(to: point) }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 1.6, lineCap: .round, lineJoin: .round))
            if values.count == 1, let point = points.first {
                Circle().fill(color).frame(width: 4, height: 4).position(point)
            }
        }
    }
}

struct DashboardSleepMiniChart: View {
    let spans: [SleepSpan]

    var body: some View {
        GeometryReader { geo in
            let start = spans.first?.start ?? Date()
            let end = spans.last?.end ?? start.addingTimeInterval(1)
            let duration = max(end.timeIntervalSince(start), 1)
            HStack(alignment: .bottom, spacing: 1) {
                ForEach(spans) { span in
                    let width = max(2, geo.size.width * span.end.timeIntervalSince(span.start) / duration)
                    RoundedRectangle(cornerRadius: 2, style: .continuous)
                        .fill(SleepStyle.color(span.stage).opacity(0.9))
                        .frame(width: width, height: height(for: span.stage, in: geo.size.height))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
        }
    }

    private func height(for stage: SleepStage, in maxHeight: CGFloat) -> CGFloat {
        switch stage {
        case .deep: return maxHeight
        case .light: return maxHeight * 0.72
        case .rem: return maxHeight * 0.55
        case .awake, .insomnia: return maxHeight * 0.32
        }
    }
}

struct InteractiveStepsChart: View {
    let bars: [DashboardStepBar]
    let selectedID: String?
    let labels: [(String, Double)]
    let onSelect: (String) -> Void

    var body: some View {
        let maxValue = max(bars.compactMap(\.steps).max() ?? 0, 1)
        let axisMax = niceMax(maxValue)
        VStack(spacing: 6) {
            GeometryReader { geo in
                let plot = CGRect(x: 0, y: 8, width: max(1, geo.size.width - 42), height: max(1, geo.size.height - 8))
                ZStack(alignment: .topLeading) {
                    Path { path in
                        for tick in [0.0, 0.25, 0.5, 0.75, 1.0] {
                            let y = plot.maxY - plot.height * tick
                            path.move(to: CGPoint(x: plot.minX, y: y))
                            path.addLine(to: CGPoint(x: plot.maxX, y: y))
                        }
                    }
                    .stroke(MetricDetailStyle.grid, style: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                    ForEach(Array(bars.enumerated()), id: \.element.id) { index, bar in
                        let selected = bar.id == selectedID
                        let slot = plot.width / CGFloat(max(bars.count, 1))
                        let x = plot.minX + slot * (CGFloat(index) + 0.5)
                        if let steps = bar.steps, steps > 0 {
                            let height = max(2, plot.height * CGFloat(steps / axisMax))
                            RoundedRectangle(cornerRadius: 4, style: .continuous)
                                .fill(
                                    LinearGradient(
                                        colors: selected
                                            ? [MetricDetailStyle.secondary(.steps), MetricDetailStyle.primary(.steps)]
                                            : [MetricDetailStyle.primary(.steps).opacity(0.38), MetricDetailStyle.primary(.steps).opacity(0.22)],
                                        startPoint: .top,
                                        endPoint: .bottom
                                    )
                                )
                                .frame(width: max(3, slot - 3), height: height)
                                .position(x: x, y: plot.maxY - height / 2)
                            if selected {
                                Circle()
                                    .fill(Color.white)
                                    .frame(width: 6, height: 6)
                                    .position(x: x, y: plot.maxY - height - 6)
                            }
                        } else if selected {
                            Circle()
                                .stroke(Color.white, lineWidth: 1.5)
                                .frame(width: 7, height: 7)
                                .position(x: x, y: plot.maxY - 6)
                        }
                    }
                    ForEach([0.0, 0.5, 1.0], id: \.self) { tick in
                        Text(MetricDetailFormat.number(axisMax * tick, kind: .steps))
                            .font(.system(size: 11))
                            .foregroundStyle(MetricDetailStyle.secondaryText)
                            .position(x: min(geo.size.width - 16, plot.maxX + 20), y: plot.maxY - plot.height * tick)
                    }
                    ChartScrubOverlay { x in
                        guard let index = DashboardActivityLogic.barIndex(at: Double(x), width: Double(plot.width), bars: bars) else { return }
                        onSelect(bars[index].id)
                    }
                    .frame(width: plot.width, height: geo.size.height)
                }
            }
            .frame(height: 200)
            GeometryReader { geo in
                let width = max(1, geo.size.width - 42)
                ForEach(Array(labels.enumerated()), id: \.offset) { _, item in
                    Text(item.0)
                        .font(.system(size: 11))
                        .foregroundStyle(MetricDetailStyle.tertiaryText)
                        .position(x: min(width - 16, max(16, width * item.1)), y: 8)
                }
            }
            .frame(height: 16)
        }
        .accessibilityElement(children: .contain)
    }

    private func niceMax(_ value: Double) -> Double {
        let step = MetricDetailLogic.niceStep(value)
        return max(step, ceil(value / step) * step)
    }
}
#endif
