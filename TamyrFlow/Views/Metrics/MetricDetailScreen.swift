#if TAMYRFLOW_BETA
import SwiftUI
import UIKit

struct MetricDetailScreen: View {
    let kind: MetricDetailKind
    let title: String
    @Binding var period: PulsePeriod
    @Binding var rangeEnd: Date
    let samples: [MetricSample]
    let isLoading: Bool
    let errorText: String?
    let watchConnected: Bool
    let showsMeasure: Bool
    let measureTitle: String
    let measureIcon: String
    let onMeasure: () -> Void
    let onConnect: () -> Void
    let onHistory: () -> Void
    let onPeriodChange: (PulsePeriod) -> Void
    let onDateChange: (Date) -> Void
    var extra: AnyView? = nil

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appRouter) private var router
    var stepsGoal: Double? = nil
    @State private var selectedID: String?
    @State private var showCalendar = false
    @State private var showFullscreen = false
    @State private var lastHapticID: String?

    private var calendar: Calendar { .current }
    private var today: Date { calendar.startOfDay(for: Date()) }
    private var window: (start: Date, endExclusive: Date) {
        MetricDetailLogic.window(period: period, endingOn: rangeEnd, calendar: calendar)
    }
    private var visible: [MetricSample] {
        MetricDetailLogic.inWindow(samples, start: window.start, endExclusive: window.endExclusive)
    }
    private var points: [MetricPlotPoint] {
        MetricDetailLogic.plotPoints(visible, kind: kind, period: period, calendar: calendar)
    }
    private var stats: MetricPeriodStats { MetricDetailLogic.stats(visible, kind: kind) }
    private var selectedPoint: MetricPlotPoint? {
        if let selectedID, let point = points.first(where: { $0.id == selectedID }) { return point }
        return points.last
    }

    var body: some View {
        ZStack {
            MetricDetailStyle.background
            VStack(spacing: 0) {
                header
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 16) {
                        MetricPeriodSelector(period: period, reduceMotion: reduceMotion) { next in
                            selectedID = nil
                            onPeriodChange(next)
                        }
                        MetricDateNavigator(
                            title: dateTitle,
                            canForward: MetricDetailLogic.canMoveForward(end: rangeEnd, today: today, calendar: calendar),
                            onBack: { shift(-1) },
                            onForward: { shift(1) },
                            onCalendar: { showCalendar = true }
                        )
                        valueHeader
                        if kind == .bloodPressure { legend }
                        chartBlock(height: 200)
                        statsRow
                        if kind == .steps { stepsGoalRow }
                        Rectangle().fill(MetricDetailStyle.divider).frame(height: 0.5)
                        recentBlock
                        if showsMeasure {
                            MetricMeasurementButton(title: measureTitle, icon: measureIcon, color: MetricDetailStyle.primary(kind), action: measureAction)
                        } else if !watchConnected && visible.isEmpty {
                            connectHint
                        }
                        if let extra { extra }
                        if let errorText, !errorText.isEmpty {
                            Text(errorText)
                                .font(.system(size: 13))
                                .foregroundStyle(MetricDetailStyle.secondaryText)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 20)
                    .padding(.top, 8)
                    .padding(.bottom, 28)
                }
            }
        }
        .navigationBarHidden(true)
        .sheet(isPresented: $showCalendar) {
            calendarSheet
        }
        .fullScreenCover(isPresented: $showFullscreen) {
            fullscreen
        }
        .onChange(of: points.map(\.id)) { _, _ in
            if let selectedID, !points.contains(where: { $0.id == selectedID }) {
                self.selectedID = nil
            }
        }
    }

    private var header: some View {
        ZStack {
            Text(title)
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(MetricDetailStyle.primaryText)
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.65)
                .lineLimit(2)
                .padding(.horizontal, 56)
            HStack {
                Button { router?.pop() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Nav.back)
                Spacer()
                Button { showCalendar = true } label: {
                    Image(systemName: "calendar")
                        .font(.system(size: 22, weight: .regular))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.MetricDetail.pickDate)
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 50)
    }

    private var dateTitle: String {
        let end = calendar.startOfDay(for: rangeEnd)
        if period == .day {
            return MetricDetailFormat.dayTitle(end, today: today, calendar: calendar)
        }
        let start = window.start
        if period == .month, let month = MetricDetailLogic.monthTitleDate(start: start, end: end, calendar: calendar) {
            return MetricDetailFormat.monthTitle(month)
        }
        return MetricDetailFormat.rangeTitle(start: start, end: end)
    }

    private var valueHeader: some View {
        VStack(spacing: 6) {
            if let point = selectedPoint {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(primaryValue(point))
                        .font(.system(size: kind == .bloodPressure ? 52 : 62, weight: .semibold))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                        .minimumScaleFactor(0.55)
                        .lineLimit(1)
                        .contentTransition(reduceMotion ? .identity : .numericText())
                    Text(MetricDetailFormat.unit(kind))
                        .font(.system(size: 22, weight: .medium))
                        .foregroundStyle(MetricDetailStyle.primary(kind))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                Text(caption(for: point))
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(MetricDetailStyle.secondaryText)
                if selectedID != nil {
                    Button(L10n.MetricDetail.backToLatest) { selectedID = nil }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(MetricDetailStyle.link)
                        .buttonStyle(.plain)
                }
            } else {
                Text("—")
                    .font(.system(size: 62, weight: .semibold))
                    .foregroundStyle(.white)
                Text(isLoading ? L10n.Pulse.syncingTitle : L10n.MetricDetail.noMeasurements)
                    .font(.system(size: 17))
                    .foregroundStyle(MetricDetailStyle.secondaryText)
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityElement(children: .combine)
    }

    private var legend: some View {
        HStack(spacing: 16) {
            legendItem(MetricDetailStyle.primary(.bloodPressure), L10n.MetricDetail.systolic)
            legendItem(MetricDetailStyle.secondary(.bloodPressure), L10n.MetricDetail.diastolic)
        }
        .frame(maxWidth: .infinity)
    }

    private func legendItem(_ color: Color, _ title: String) -> some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(MetricDetailStyle.secondaryText)
        }
    }

    private func chartBlock(height: CGFloat) -> some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack {
                Spacer()
                Button { showFullscreen = true } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MetricDetailStyle.tertiaryText)
                        .frame(width: 44, height: 32)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Nav.expandChart)
            }
            if points.isEmpty {
                Text(L10n.MetricDetail.noMeasurements)
                    .font(.system(size: 15))
                    .foregroundStyle(MetricDetailStyle.tertiaryText)
                    .frame(maxWidth: .infinity, minHeight: height)
            } else if kind == .steps {
                MetricStepsChart(
                    points: points,
                    period: period,
                    windowStart: window.start,
                    windowEnd: window.endExclusive,
                    selectedID: selectedID,
                    height: height,
                    onSelect: select
                )
            } else {
                MetricLineChart(
                    kind: kind,
                    points: points,
                    period: period,
                    windowStart: window.start,
                    windowEnd: period == .day ? window.endExclusive : window.endExclusive,
                    selectedID: selectedID,
                    height: height,
                    onSelect: select
                )
            }
        }
    }

    private var statsRow: some View {
        let items = statItems
        return HStack(spacing: 0) {
            ForEach(Array(items.enumerated()), id: \.offset) { index, item in
                if index > 0 {
                    Rectangle()
                        .fill(MetricDetailStyle.divider)
                        .frame(width: 0.5, height: 40)
                }
                VStack(spacing: 6) {
                    Text(item.0)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(MetricDetailStyle.secondaryText)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(item.1)
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.top, 8)
        .accessibilityElement(children: .combine)
    }

    private var statItems: [(String, String)] {
        if kind == .steps {
            if period == .day {
                let summary = MetricDetailLogic.stepDaySummary(points: points, dayTotal: visible.map(\.value).max())
                return [
                    (L10n.MetricDetail.stepsTotal, MetricDetailFormat.number(summary.total, kind: .steps)),
                    (summary.hourly ? L10n.MetricDetail.stepsHourAverage : L10n.MetricDetail.stepsDayAverage, MetricDetailFormat.number(summary.average, kind: .steps)),
                    (summary.hourly ? L10n.MetricDetail.stepsHourMaximum : L10n.MetricDetail.stepsDayMaximum, MetricDetailFormat.number(summary.maximum, kind: .steps))
                ]
            }
            let summary = MetricDetailLogic.stepPeriodStats(dailyTotals: dailyStepTotals)
            return [
                (L10n.MetricDetail.stepsTotal, MetricDetailFormat.number(summary.total, kind: .steps)),
                (L10n.MetricDetail.stepsDayAverage, MetricDetailFormat.number(summary.average, kind: .steps)),
                (L10n.MetricDetail.stepsDayMaximum, MetricDetailFormat.number(summary.maximum, kind: .steps))
            ]
        }
        if kind == .bloodPressure {
            return [
                (L10n.Pulse.minimum, pairText(stats.minimum, stats.minimumSecondary)),
                (L10n.HRV.average, pairText(stats.average, stats.averageSecondary)),
                (L10n.Pulse.maximum, pairText(stats.maximum, stats.maximumSecondary))
            ]
        }
        return [
            (L10n.Pulse.minimum, MetricDetailFormat.number(stats.minimum, kind: kind)),
            (L10n.HRV.average, MetricDetailFormat.number(stats.average, kind: kind)),
            (L10n.Pulse.maximum, MetricDetailFormat.number(stats.maximum, kind: kind))
        ]
    }

    private var dailyStepTotals: [Double] {
        MetricDetailLogic.dailyPoints(visible, kind: .steps, calendar: calendar).map(\.value)
    }

    private var recentBlock: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(L10n.Pulse.recentTitle)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                Spacer()
                Button(action: onHistory) {
                    Text(L10n.MetricDetail.seeAll)
                        .font(.system(size: 15, weight: .medium))
                        .foregroundStyle(MetricDetailStyle.link)
                }
                .buttonStyle(.plain)
            }
            .padding(.bottom, 4)
            let rows = MetricDetailLogic.recent(visible)
            if rows.isEmpty {
                Text(L10n.MetricDetail.noMeasurements)
                    .font(.system(size: 15))
                    .foregroundStyle(MetricDetailStyle.tertiaryText)
                    .padding(.vertical, 8)
            } else {
                ForEach(rows) { row in
                    HStack {
                        Text(recentTime(row.date))
                            .font(.system(size: 16))
                            .foregroundStyle(MetricDetailStyle.secondaryText)
                        Spacer()
                        Text(recentValue(row))
                            .font(.system(size: 16, weight: .medium))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(minHeight: 40)
                    Rectangle().fill(MetricDetailStyle.divider).frame(height: 0.5)
                }
            }
        }
    }

    private var connectHint: some View {
        Button(action: onConnect) {
            Text(L10n.Pulse.connectCTATitle)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(MetricDetailStyle.link)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var stepsGoalRow: some View {
        if let stepsGoal, stepsGoal > 0 {
            let total = period == .day ? (visible.map(\.value).max() ?? 0) : dailyStepTotals.reduce(0, +)
            let ratio = min(1, max(0, total / stepsGoal))
            VStack(alignment: .leading, spacing: 6) {
                HStack {
                    Text(L10n.MetricDetail.stepsGoal)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(MetricDetailStyle.secondaryText)
                    Spacer()
                    Text("\(MetricDetailFormat.number(total, kind: .steps)) / \(MetricDetailFormat.number(stepsGoal, kind: .steps))")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                }
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(MetricDetailStyle.segmentBackground)
                        Capsule()
                            .fill(MetricDetailStyle.primary(.steps))
                            .frame(width: geo.size.width * ratio)
                    }
                }
                .frame(height: 6)
            }
        }
    }

    private var calendarSheet: some View {
        NavigationStack {
            DatePicker(
                L10n.MetricDetail.pickDate,
                selection: Binding(
                    get: { rangeEnd },
                    set: { onDateChange(MetricDetailLogic.clampedEnd($0, today: today, calendar: calendar)) }
                ),
                in: ...Date(),
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .padding()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.MetricDetail.done) { showCalendar = false }
                }
            }
        }
        .presentationDetents([.medium, .large])
    }

    private var fullscreen: some View {
        ZStack {
            MetricDetailStyle.background
            VStack(spacing: 12) {
                HStack {
                    Text(title)
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                    Spacer()
                    Button(L10n.Nav.close) { showFullscreen = false }
                        .foregroundStyle(MetricDetailStyle.link)
                }
                valueHeader
                MetricPeriodSelector(period: period, reduceMotion: reduceMotion) { next in
                    selectedID = nil
                    onPeriodChange(next)
                }
                GeometryReader { geo in
                    chartBlock(height: max(220, geo.size.height - 8))
                }
                statsRow
            }
            .padding(20)
        }
    }

    private func primaryValue(_ point: MetricPlotPoint) -> String {
        if kind == .bloodPressure, let secondary = point.secondary {
            return "\(Int(point.value.rounded()))/\(Int(secondary.rounded()))"
        }
        return MetricDetailFormat.number(point.value, kind: kind)
    }

    private func caption(for point: MetricPlotPoint) -> String {
        if MetricDetailLogic.showsClockTime(period: period, isAggregate: point.isAggregate) {
            return String(format: L10n.MetricDetail.atTime, MetricDetailFormat.clock(point.date))
        }
        if period == .day {
            return L10n.MetricDetail.dayTotal
        }
        if kind == .steps, point.isAggregate, period == .day, points.count > 1 {
            return String(format: L10n.MetricDetail.atTime, MetricDetailFormat.clock(point.date))
        }
        if period == .week {
            return String(format: L10n.MetricDetail.dayAverage, MetricDetailFormat.dayMonth(point.date))
        }
        return String(format: L10n.MetricDetail.dayAverage, MetricDetailFormat.dayMonth(point.date))
    }

    private func recentValue(_ row: MetricSample) -> String {
        if kind == .bloodPressure { return MetricDetailFormat.pair(row) }
        if kind == .spo2 { return "\(MetricDetailFormat.number(row.value, kind: kind))%" }
        return MetricDetailFormat.valueWithUnit(row, kind: kind)
    }

    private func recentTime(_ date: Date) -> String {
        if period == .day { return MetricDetailFormat.clock(date) }
        return "\(MetricDetailFormat.dayMonth(date)), \(MetricDetailFormat.clock(date))"
    }

    private func pairText(_ value: Double?, _ secondary: Double?) -> String {
        guard let value, let secondary else { return "—" }
        return "\(Int(value.rounded()))/\(Int(secondary.rounded()))"
    }

    private func shift(_ direction: Int) {
        let next = MetricDetailLogic.shift(rangeEnd, period: period, by: direction, calendar: calendar)
        guard direction < 0 || MetricDetailLogic.canMoveForward(end: rangeEnd, today: today, calendar: calendar) else { return }
        selectedID = nil
        onDateChange(MetricDetailLogic.clampedEnd(next, today: today, calendar: calendar))
    }

    private func select(_ id: String) {
        guard selectedID != id else { return }
        selectedID = id
        if lastHapticID != id {
            lastHapticID = id
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func measureAction() {
        if watchConnected { onMeasure() } else { onConnect() }
    }
}

struct MetricPeriodSelector: View {
    let period: PulsePeriod
    var reduceMotion: Bool
    let onSelect: (PulsePeriod) -> Void
    @Namespace private var selection

    var body: some View {
        HStack(spacing: 0) {
            ForEach(PulsePeriod.allCases) { item in
                Button { onSelect(item) } label: {
                    Text(L10n.Pulse.periodLabel(item))
                        .font(.system(size: 16, weight: item == period ? .semibold : .medium))
                        .foregroundStyle(item == period ? Color.white : MetricDetailStyle.secondaryText)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if item == period {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(MetricDetailStyle.selectedSegment)
                                    .matchedGeometryEffect(id: "period", in: selection)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(item == period ? .isSelected : [])
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(MetricDetailStyle.segmentBackground))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: period)
    }
}

struct MetricDateNavigator: View {
    let title: String
    let canForward: Bool
    let onBack: () -> Void
    let onForward: () -> Void
    let onCalendar: () -> Void

    var body: some View {
        HStack {
            Button(action: onBack) {
                Image(systemName: "chevron.left")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            Button(action: onCalendar) {
                Text(title)
                    .font(.system(size: 17, weight: .medium))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .minimumScaleFactor(0.7)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.plain)
            Button(action: onForward) {
                Image(systemName: "chevron.right")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(.white.opacity(canForward ? 1 : 0.25))
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .disabled(!canForward)
        }
    }
}

struct MetricMeasurementButton: View {
    let title: String
    let icon: String
    let color: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: icon)
                Text(title)
                    .font(.system(size: 17, weight: .semibold))
            }
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background(
                RoundedRectangle(cornerRadius: 17, style: .continuous)
                    .fill(color.opacity(0.14))
            )
        }
        .buttonStyle(.plain)
    }
}

struct MetricLineChart: View {
    let kind: MetricDetailKind
    let points: [MetricPlotPoint]
    let period: PulsePeriod
    let windowStart: Date
    let windowEnd: Date
    let selectedID: String?
    let height: CGFloat
    let onSelect: (String) -> Void

    var body: some View {
        let axis = MetricDetailLogic.axis(
            kind: kind,
            values: points.map(\.value),
            secondary: points.compactMap(\.secondary)
        )
        VStack(spacing: 6) {
            GeometryReader { geo in
                let plot = CGRect(x: 0, y: 8, width: max(1, geo.size.width - 42), height: max(1, geo.size.height - 12))
                ZStack(alignment: .topLeading) {
                    grid(in: plot, axis: axis)
                    line(in: plot, axis: axis, secondary: false)
                    if kind == .bloodPressure {
                        line(in: plot, axis: axis, secondary: true)
                    }
                    markers(in: plot, axis: axis)
                    cursor(in: plot, axis: axis)
                    axisLabels(axis: axis, plot: plot, width: geo.size.width)
                    ChartScrubOverlay { x in
                        select(x: x, width: plot.width)
                    }
                    .frame(width: plot.width, height: geo.size.height)
                }
            }
            .frame(height: height)
            xLabels(plotWidthInset: 42)
        }
    }

    private func grid(in plot: CGRect, axis: MetricAxis) -> some View {
        Path { path in
            for tick in axis.ticks {
                let y = yPosition(tick, axis: axis, plot: plot)
                path.move(to: CGPoint(x: plot.minX, y: y))
                path.addLine(to: CGPoint(x: plot.maxX, y: y))
            }
        }
        .stroke(MetricDetailStyle.grid, style: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
    }

    private func line(in plot: CGRect, axis: MetricAxis, secondary: Bool) -> some View {
        let color = secondary ? MetricDetailStyle.secondary(kind) : MetricDetailStyle.primary(kind)
        return ZStack {
            fill(in: plot, axis: axis, secondary: secondary, color: color)
            Path { path in
                var started = false
                for point in points {
                    guard let value = secondary ? point.secondary : point.value else { continue }
                    let cg = position(point.date, value: value, axis: axis, plot: plot)
                    if !started || !point.connected {
                        path.move(to: cg)
                        started = true
                    } else {
                        path.addLine(to: cg)
                    }
                }
            }
            .stroke(color, style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
        }
        .mask(
            Rectangle()
                .frame(width: plot.width, height: plot.height)
                .position(x: plot.midX, y: plot.midY)
        )
    }

    private func fill(in plot: CGRect, axis: MetricAxis, secondary: Bool, color: Color) -> some View {
        Path { path in
            var segment: [CGPoint] = []
            func flush() {
                guard let first = segment.first, let last = segment.last else { return }
                path.move(to: CGPoint(x: first.x, y: plot.maxY))
                path.addLine(to: first)
                for point in segment.dropFirst() { path.addLine(to: point) }
                path.addLine(to: CGPoint(x: last.x, y: plot.maxY))
                path.closeSubpath()
                segment.removeAll()
            }
            for point in points {
                guard let value = secondary ? point.secondary : point.value else { continue }
                let cg = position(point.date, value: value, axis: axis, plot: plot)
                if !point.connected { flush() }
                segment.append(cg)
            }
            flush()
        }
        .fill(
            LinearGradient(
                colors: [color.opacity(secondary ? 0.10 : 0.24), color.opacity(0.08), color.opacity(0)],
                startPoint: .top,
                endPoint: .bottom
            )
        )
    }

    private func markers(in plot: CGRect, axis: MetricAxis) -> some View {
        let showAll = points.count <= 48
        return ForEach(points) { point in
            let selected = point.id == selectedID
            marker(selected: selected, color: kind == .bloodPressure ? MetricDetailStyle.primary(kind) : MetricDetailStyle.secondary(kind), showAll: showAll)
                .position(position(point.date, value: point.value, axis: axis, plot: plot))
            if kind == .bloodPressure, let secondary = point.secondary {
                marker(selected: selected, color: MetricDetailStyle.secondary(kind), showAll: showAll)
                    .position(position(point.date, value: secondary, axis: axis, plot: plot))
            }
            if selected {
                Circle()
                    .stroke(MetricDetailStyle.primary(kind).opacity(0.45), lineWidth: 3)
                    .frame(width: 16, height: 16)
                    .position(position(point.date, value: point.value, axis: axis, plot: plot))
            }
        }
    }

    private func cursor(in plot: CGRect, axis: MetricAxis) -> some View {
        Group {
            if let point = points.first(where: { $0.id == selectedID }) {
                let x = position(point.date, value: point.value, axis: axis, plot: plot).x
                Path { path in
                    path.move(to: CGPoint(x: x, y: plot.minY))
                    path.addLine(to: CGPoint(x: x, y: plot.maxY))
                }
                .stroke(Color.white.opacity(0.7), lineWidth: 1)
            }
        }
    }

    private func axisLabels(axis: MetricAxis, plot: CGRect, width: CGFloat) -> some View {
        ForEach(axis.ticks, id: \.self) { tick in
            Text(MetricDetailFormat.axisLabel(tick, kind: kind))
                .font(.system(size: 12))
                .foregroundStyle(MetricDetailStyle.secondaryText)
                .position(x: min(width - 16, plot.maxX + 20), y: yPosition(tick, axis: axis, plot: plot))
        }
    }

    private func marker(selected: Bool, color: Color, showAll: Bool) -> some View {
        Circle()
            .fill(selected ? Color.white : color)
            .frame(width: selected ? 8 : 3.5, height: selected ? 8 : 3.5)
            .opacity(showAll || selected ? 1 : 0)
    }

    private func xLabels(plotWidthInset: CGFloat) -> some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width - plotWidthInset)
            ForEach(Array(labelItems.enumerated()), id: \.offset) { _, item in
                Text(item.label)
                    .font(.system(size: 11))
                    .foregroundStyle(MetricDetailStyle.tertiaryText)
                    .position(x: min(width - 14, max(14, width * item.fraction)), y: 8)
            }
        }
        .frame(height: 16)
    }

    private var labelItems: [(label: String, fraction: Double)] {
        switch period {
        case .day:
            return [("00:00", 0), ("06:00", 0.25), ("12:00", 0.5), ("18:00", 0.75)]
        case .week:
            return (0..<7).compactMap { offset in
                guard let date = Calendar.current.date(byAdding: .day, value: offset, to: windowStart) else { return nil }
                return (MetricDetailFormat.weekday(date), (Double(offset) + 0.5) / 7)
            }
        case .month:
            let days = max(1, Calendar.current.dateComponents([.day], from: windowStart, to: windowEnd).day ?? 30)
            return [0, 6, 13, 20, 27].compactMap { offset in
                guard offset < days, let date = Calendar.current.date(byAdding: .day, value: offset, to: windowStart) else { return nil }
                return ("\(Calendar.current.component(.day, from: date))", (Double(offset) + 0.5) / Double(days))
            }
        }
    }

    private func position(_ date: Date, value: Double, axis: MetricAxis, plot: CGRect) -> CGPoint {
        let xDate: Date
        if period == .day {
            xDate = date
        } else {
            xDate = Calendar.current.startOfDay(for: date).addingTimeInterval(12 * 3600)
        }
        let start = period == .day ? windowStart : windowStart
        let end = period == .day ? windowEnd : windowEnd
        let x = plot.minX + plot.width * MetricDetailLogic.fraction(of: xDate, start: start, end: end)
        return CGPoint(x: x, y: yPosition(value, axis: axis, plot: plot))
    }

    private func yPosition(_ value: Double, axis: MetricAxis, plot: CGRect) -> CGFloat {
        let span = max(axis.maximum - axis.minimum, 0.001)
        let ratio = (value - axis.minimum) / span
        return plot.maxY - plot.height * ratio
    }

    private func select(x: CGFloat, width: CGFloat) {
        let fraction = width > 0 ? Double(x / width) : 0
        let start = windowStart
        let end = windowEnd
        let target = MetricDetailLogic.date(at: fraction, start: start, end: end)
        let dates = points.map { point -> Date in
            period == .day ? point.date : Calendar.current.startOfDay(for: point.date).addingTimeInterval(12 * 3600)
        }
        guard let index = MetricDetailLogic.nearestIndex(dates: dates, to: target) else { return }
        onSelect(points[index].id)
    }
}

struct MetricStepsChart: View {
    let points: [MetricPlotPoint]
    let period: PulsePeriod
    let windowStart: Date
    let windowEnd: Date
    let selectedID: String?
    let height: CGFloat
    let onSelect: (String) -> Void

    var body: some View {
        let axis = MetricDetailLogic.axis(kind: .steps, values: points.map(\.value))
        VStack(spacing: 6) {
            GeometryReader { geo in
                let plot = CGRect(x: 0, y: 8, width: max(1, geo.size.width - 42), height: max(1, geo.size.height - 12))
                ZStack(alignment: .topLeading) {
                    Path { path in
                        for tick in axis.ticks {
                            let y = yPosition(tick, axis: axis, plot: plot)
                            path.move(to: CGPoint(x: plot.minX, y: y))
                            path.addLine(to: CGPoint(x: plot.maxX, y: y))
                        }
                    }
                    .stroke(MetricDetailStyle.grid, style: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                    ForEach(points) { point in
                        let selected = point.id == selectedID
                        let top = yPosition(point.value, axis: axis, plot: plot)
                        let barHeight = max(4, plot.maxY - top)
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        MetricDetailStyle.secondary(.steps).opacity(selected ? 1 : 0.8),
                                        MetricDetailStyle.primary(.steps).opacity(selected ? 1 : 0.55)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: barWidth(plot: plot), height: barHeight)
                            .position(x: xPosition(point.date, plot: plot), y: plot.maxY - barHeight / 2)
                            .accessibilityLabel(MetricDetailFormat.number(point.value, kind: .steps))
                    }
                    ForEach(axis.ticks, id: \.self) { tick in
                        Text(MetricDetailFormat.axisLabel(tick, kind: .steps))
                            .font(.system(size: 12))
                            .foregroundStyle(MetricDetailStyle.secondaryText)
                            .position(x: min(geo.size.width - 16, plot.maxX + 20), y: yPosition(tick, axis: axis, plot: plot))
                    }
                    ChartScrubOverlay { x in
                        select(x: x, width: plot.width)
                    }
                    .frame(width: plot.width, height: geo.size.height)
                }
            }
            .frame(height: height)
            xLabels
        }
    }

    private var xLabels: some View {
        HStack {
            Text(leadingLabel)
            Spacer()
            Text(trailingLabel)
        }
        .font(.system(size: 11))
        .foregroundStyle(MetricDetailStyle.tertiaryText)
        .padding(.trailing, 36)
    }

    private var leadingLabel: String {
        if period == .day, points.count > 1 { return "00:00" }
        return MetricDetailFormat.dayMonth(windowStart)
    }

    private var trailingLabel: String {
        if period == .day, points.count > 1 { return "18:00" }
        let end = Calendar.current.date(byAdding: .day, value: -1, to: windowEnd) ?? windowStart
        return MetricDetailFormat.dayMonth(end)
    }

    private func barWidth(plot: CGRect) -> CGFloat {
        let slots = period == .day && points.count > 1 ? 24 : max(points.count, 1)
        return max(3, min(14, plot.width / CGFloat(slots) - 3))
    }

    private func xPosition(_ date: Date, plot: CGRect) -> CGFloat {
        let start = windowStart
        let end = windowEnd
        let fraction = MetricDetailLogic.fraction(of: date, start: start, end: end)
        return plot.minX + plot.width * fraction
    }

    private func yPosition(_ value: Double, axis: MetricAxis, plot: CGRect) -> CGFloat {
        let span = max(axis.maximum - axis.minimum, 0.001)
        let ratio = (value - axis.minimum) / span
        return plot.maxY - plot.height * ratio
    }

    private func select(x: CGFloat, width: CGFloat) {
        let fraction = width > 0 ? Double(x / width) : 0
        let target = MetricDetailLogic.date(at: fraction, start: windowStart, end: windowEnd)
        guard let index = MetricDetailLogic.nearestIndex(dates: points.map(\.date), to: target) else { return }
        onSelect(points[index].id)
    }
}

#if DEBUG
#Preview("Pulse detail") {
    MetricDetailScreen(
        kind: .pulse,
        title: "Pulse",
        period: .constant(.day),
        rangeEnd: .constant(Calendar.current.startOfDay(for: Date())),
        samples: [
            MetricSample(id: "1", date: Date().addingTimeInterval(-3600), value: 68, secondary: nil),
            MetricSample(id: "2", date: Date(), value: 72, secondary: nil)
        ],
        isLoading: false,
        errorText: nil,
        watchConnected: true,
        showsMeasure: true,
        measureTitle: "Measure",
        measureIcon: "waveform.path.ecg",
        onMeasure: {},
        onConnect: {},
        onHistory: {},
        onPeriodChange: { _ in },
        onDateChange: { _ in }
    )
}
#endif
#endif
