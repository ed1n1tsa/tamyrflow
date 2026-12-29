#if DEBUG || TAMYRFLOW_BETA
import SwiftUI

/// Stages of one night on a time axis. Each lane holds its name above the bars, so the plot keeps the full width.
struct SleepHypnogramView: View {
    let timeline: SleepTimeline

    @State private var selected: SleepSpan?
    @State private var isScrubbing = false
    @ScaledMetric(relativeTo: .caption2) private var labelSize: CGFloat = 10
    @ScaledMetric(relativeTo: .caption2) private var barHeight: CGFloat = 16

    private var labelHeight: CGFloat { ceil(labelSize * 1.3) }
    private var laneHeight: CGFloat { labelHeight + barHeight + 10 }
    private var plotHeight: CGFloat { laneHeight * CGFloat(timeline.levels.count) }

    #if TAMYRFLOW_BETA
    @Environment(\.locale) private var appLocale
    #endif

    var body: some View {
        #if TAMYRFLOW_BETA
        let _ = appLocale
        #endif
        VStack(alignment: .leading, spacing: 12) {
            tooltip
            GeometryReader { geo in
                let width = geo.size.width
                VStack(spacing: 6) {
                    plot(width: width)
                        .frame(width: width, height: plotHeight)
                    axis(width: width)
                        .frame(width: width, height: labelHeight, alignment: .leading)
                }
            }
            .frame(height: plotHeight + 6 + labelHeight)
        }
        .onChange(of: timeline) { _, _ in selected = nil }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(L10n.SleepScreen.chart)
        .accessibilityValue(selected.map(accessibilityText) ?? "")
        .accessibilityAdjustableAction { direction in
            let spans = timeline.spans
            let current = selected.flatMap { spans.firstIndex(of: $0) }
            switch direction {
            case .increment: selected = spans[min((current ?? -1) + 1, spans.count - 1)]
            case .decrement: selected = spans[max((current ?? spans.count) - 1, 0)]
            @unknown default: break
            }
        }
    }

    private func accessibilityText(_ span: SleepSpan) -> String {
        "\(L10n.SleepScreen.stage(span.stage)), \(range(span)), \(SleepFormat.duration(span.minutes))"
    }

    private func range(_ span: SleepSpan) -> String {
        "\(SleepFormat.clock(span.start)) – \(SleepFormat.clock(span.end))"
    }

    // MARK: - Tooltip

    private var tooltip: some View {
        ZStack(alignment: .leading) {
            // Keeps the height of the tooltip, so the chart does not jump on selection.
            if let first = timeline.spans.first {
                tooltipContent(first).hidden()
            }
            if let selected {
                tooltipContent(selected)
                    .transition(.opacity)
            } else {
                Label(L10n.SleepScreen.chartHint, systemImage: "hand.tap")
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .transition(.opacity)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(SleepStyle.inset))
        .animation(.easeOut(duration: 0.15), value: selected == nil)
    }

    private func tooltipContent(_ span: SleepSpan) -> some View {
        HStack(alignment: .top, spacing: 10) {
            RoundedRectangle(cornerRadius: 2)
                .fill(SleepStyle.color(span.stage))
                .frame(width: 4)
            VStack(alignment: .leading, spacing: 2) {
                Text(L10n.SleepScreen.stage(span.stage))
                    .font(AppFont.interBold(13))
                    .foregroundStyle(.white)
                Text("\(range(span)) · \(SleepFormat.duration(span.minutes))")
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.muted)
                    .monospacedDigit()
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Plot

    private func plot(width: CGFloat) -> some View {
        ZStack(alignment: .topLeading) {
            Canvas { context, size in
                draw(in: &context, size: size)
            }
            ForEach(Array(timeline.levels.enumerated()), id: \.element) { index, stage in
                Text(L10n.SleepScreen.stage(stage))
                    .font(.custom("Inter-Bold", fixedSize: labelSize))
                    .foregroundStyle(ProfileTheme.muted)
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .frame(width: max(width - 4, 0), height: labelHeight, alignment: .leading)
                    .offset(x: 2, y: CGFloat(index) * laneHeight + 2)
            }
        }
        .clipped()
        .contentShape(Rectangle())
        #if TAMYRFLOW_BETA
        .overlay {
            ChartScrubOverlay { x in
                if let span = span(at: x, width: width) { selected = span }
            }
        }
        #else
        .gesture(
            SpatialTapGesture().onEnded { value in
                let span = span(at: value.location.x, width: width)
                selected = span == selected ? nil : span
            }
        )
        // Only a sideways move scrubs, so the page still scrolls vertically.
        .simultaneousGesture(
            DragGesture(minimumDistance: 8)
                .onChanged { value in
                    if !isScrubbing {
                        guard abs(value.translation.width) > abs(value.translation.height) else { return }
                        isScrubbing = true
                    }
                    if let span = span(at: value.location.x, width: width) { selected = span }
                }
                .onEnded { _ in isScrubbing = false }
        )
        #endif
    }

    private func span(at x: CGFloat, width: CGFloat) -> SleepSpan? {
        guard width > 0 else { return nil }
        return timeline.span(at: Double(x / width))
    }

    private func barRect(_ span: SleepSpan, width: CGFloat) -> CGRect {
        let frame = timeline.frame(of: span, width: Double(width))
        let lane = CGFloat(timeline.levels.firstIndex(of: span.stage) ?? 0)
        return CGRect(x: frame.x, y: lane * laneHeight + labelHeight + 5, width: frame.width, height: barHeight)
    }

    private func draw(in context: inout GraphicsContext, size: CGSize) {
        let levels = timeline.levels
        var grid = Path()
        for index in 0...levels.count {
            let y = min(CGFloat(index) * laneHeight, size.height - 0.5)
            grid.move(to: CGPoint(x: 0, y: y))
            grid.addLine(to: CGPoint(x: size.width, y: y))
        }
        for hour in timeline.hours {
            let x = CGFloat(timeline.position(of: hour)) * size.width
            for index in levels.indices {
                let top = CGFloat(index) * laneHeight + labelHeight + 3
                grid.move(to: CGPoint(x: x, y: top))
                grid.addLine(to: CGPoint(x: x, y: CGFloat(index + 1) * laneHeight))
            }
        }
        context.stroke(grid, with: .color(.white.opacity(0.07)), lineWidth: 1)

        let rects = timeline.spans.map { barRect($0, width: size.width) }
        for index in rects.indices.dropFirst() {
            let previous = timeline.spans[index - 1]
            let current = timeline.spans[index]
            guard previous.end == current.start else { continue }
            let from = rects[index - 1]
            let to = rects[index]
            var link = Path()
            link.move(to: CGPoint(x: to.minX, y: from.midY))
            link.addLine(to: CGPoint(x: to.minX, y: to.midY))
            context.stroke(
                link,
                with: .linearGradient(
                    Gradient(colors: [SleepStyle.color(previous.stage).opacity(0.35), SleepStyle.color(current.stage).opacity(0.35)]),
                    startPoint: CGPoint(x: to.minX, y: from.midY),
                    endPoint: CGPoint(x: to.minX, y: to.midY)
                ),
                lineWidth: 1
            )
        }

        for (span, rect) in zip(timeline.spans, rects) {
            let radius = min(4, rect.width / 2, rect.height / 2)
            let isDimmed = selected != nil && selected != span
            context.fill(
                Path(roundedRect: rect, cornerRadius: radius, style: .continuous),
                with: .color(SleepStyle.color(span.stage).opacity(isDimmed ? 0.4 : 1))
            )
        }

        if let selected {
            let rect = barRect(selected, width: size.width)
            var cursor = Path()
            cursor.move(to: CGPoint(x: rect.midX, y: 0))
            cursor.addLine(to: CGPoint(x: rect.midX, y: size.height))
            context.stroke(cursor, with: .color(.white.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        }
    }

    // MARK: - Axis

    private func axis(width: CGFloat) -> some View {
        let labelWidth = SleepStyle.textWidth("00:00", size: labelSize) + 4
        let labels = timeline.labels(width: Double(width), labelWidth: Double(labelWidth))
        return ZStack(alignment: .leading) {
            ForEach(labels, id: \.date) { label in
                Text(SleepFormat.clock(label.date))
                    .font(.custom("Inter-Bold", fixedSize: labelSize))
                    .foregroundStyle(ProfileTheme.muted)
                    .lineLimit(1)
                    .fixedSize()
                    .frame(width: labelWidth)
                    .offset(x: CGFloat(label.center) - labelWidth / 2)
            }
        }
    }
}
#endif
