#if TAMYRFLOW_BETA
import SwiftUI
import UIKit

struct BetaIndicatorsView: View {
    @ObservedObject var service: IndicatorsService
    var isActive: Bool
    @EnvironmentObject private var language: LanguageStore
    @Environment(\.appRouter) private var router
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @ObservedObject private var sleepSync = BetaSleepSyncService.shared
    @ObservedObject private var watchSync = WatchFullSyncService.shared
    @ObservedObject private var hrv = HRVHistoryStore.shared
    @ObservedObject private var sleepStore = SleepHistoryStore.shared
    @ObservedObject private var notifications = AppNotificationsStore.shared

    @State private var expanded: IndicatorMetric?
    @State private var selectedDate: Date?
    @State private var showCalendar = false
    @State private var lastHaptic: Date?

    private var calendar: Calendar { .current }
    private let tertiary = Color(red: 157 / 255, green: 170 / 255, blue: 194 / 255)

    var body: some View {
        let _ = language.revision
        ScrollViewReader { proxy in
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 12) {
                    header
                    periodSelector
                    MetricDateNavigator(
                        title: MetricDetailFormat.rangeTitle(start: service.rangeStart, end: service.rangeEnd),
                        canForward: IndicatorPresentationLogic.canMoveForward(end: service.rangeEnd, today: Date(), calendar: calendar),
                        onBack: { shift(-1) },
                        onForward: { shift(1) },
                        onCalendar: { showCalendar = true }
                    )
                    Text(L10n.Indicators.periodAverages)
                        .font(.system(size: 14))
                        .foregroundStyle(MetricDetailStyle.secondaryText)
                    Rectangle().fill(MetricDetailStyle.divider).frame(height: 0.5)
                    if let error = service.lastError {
                        Text(error)
                            .font(.system(size: 13))
                            .foregroundStyle(MetricDetailStyle.secondaryText)
                    }
                    ForEach(IndicatorMetric.allCases) { metric in
                        metricBlock(metric)
                            .id(metric.id)
                        Rectangle().fill(MetricDetailStyle.divider).frame(height: 0.5)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            .onChange(of: expanded) { _, metric in
                guard let metric else { return }
                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.25)) {
                    proxy.scrollTo(metric.id, anchor: .top)
                }
            }
        }
        .background { MetricDetailStyle.background }
        .task { await reload() }
        .onChange(of: watchSync.finishedAt) { _, _ in Task { await service.refresh() } }
        .onChange(of: isActive) { _, active in
            guard active else { return }
            Task { await service.refreshIfStale() }
        }
        .onReturnToRoot(.metrics) { Task { await service.refreshIfStale() } }
        .refreshOnReturn { Task { await service.refreshIfDayChanged() } }
        .refreshable {
            await watchSync.sync(.pull)
            await service.refresh()
            loadSleepDays()
        }
        .sheet(isPresented: $showCalendar) {
            DatePicker(
                L10n.Indicators.pickDate,
                selection: Binding(
                    get: { service.rangeEnd },
                    set: { date in
                        Task { await service.setRangeEnd(IndicatorPresentationLogic.clampedEnd(date, today: Date(), calendar: calendar)) }
                    }
                ),
                in: ...Date(),
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .padding()
            .presentationDetents([.medium, .large])
        }
    }

    private var header: some View {
        HStack {
            Text(L10n.Indicators.screenTitle)
                .font(.system(size: 32, weight: .bold))
                .foregroundStyle(.white)
            Spacer()
            Button { showCalendar = true } label: {
                Image(systemName: "calendar")
                    .font(.system(size: 22))
                    .foregroundStyle(.white)
                    .frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Indicators.pickDate)
            Button { router?.push(.notifications) } label: {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: "bell")
                        .font(.system(size: 22))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                    if notifications.unreadCount > 0 {
                        Circle().fill(Color.red).frame(width: 7, height: 7).offset(x: -8, y: 8)
                    }
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.Home.notifications)
        }
    }

    private var periodSelector: some View {
        HStack(spacing: 0) {
            ForEach(IndicatorsPeriod.allCases) { period in
                Button {
                    selectedDate = nil
                    Task { await service.setPeriod(period) }
                } label: {
                    Text(L10n.Indicators.periodLabel(period))
                        .font(.system(size: 15, weight: service.period == period ? .semibold : .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .background {
                            if service.period == period {
                                RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(MetricDetailStyle.selectedSegment)
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(MetricDetailStyle.segmentBackground))
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.2), value: service.period)
    }

    private func metricBlock(_ metric: IndicatorMetric) -> some View {
        let model = presentation(metric)
        let open = expanded == metric
        return VStack(alignment: .leading, spacing: 10) {
            Button {
                withAnimation(reduceMotion ? nil : .easeInOut(duration: open ? 0.22 : 0.28)) {
                    expanded = IndicatorPresentationLogic.toggleExpanded(current: expanded, tapped: metric)
                    selectedDate = nil
                }
            } label: {
                HStack(spacing: 10) {
                    Image(systemName: icon(metric))
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(color(metric))
                        .frame(width: 24)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(title(metric))
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                        HStack(alignment: .firstTextBaseline, spacing: 4) {
                            Text(model.valueText)
                                .font(.system(size: 24, weight: .bold))
                                .foregroundStyle(.white)
                                .monospacedDigit()
                            if let unit = model.unit {
                                Text(unit)
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundStyle(color(metric))
                            }
                        }
                    }
                    Spacer(minLength: 8)
                    miniChart(metric, days: model.days)
                        .frame(width: 108, height: 40)
                    Image(systemName: open ? "chevron.up" : "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MetricDetailStyle.secondaryText)
                }
                .frame(minHeight: 72)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(title(metric)), \(model.valueText)")
            .accessibilityHint(open ? L10n.Indicators.collapse : L10n.Indicators.expand)
            .accessibilityAddTraits(open ? .isSelected : [])

            if open {
                expandedBody(metric, model: model)
                    .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
    }

    private func expandedBody(_ metric: IndicatorMetric, model: MetricPresentation) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L10n.Indicators.averagePeriod)
                .font(.system(size: 14))
                .foregroundStyle(MetricDetailStyle.secondaryText)
            Text(String(format: L10n.Indicators.coverageFormat, model.summary.coveredDays, model.summary.periodDays))
                .font(.system(size: 13))
                .foregroundStyle(tertiary)
            if model.days.allSatisfy({ $0.value == nil }) {
                Text(L10n.Indicators.noPeriodData)
                    .font(.system(size: 15))
                    .foregroundStyle(MetricDetailStyle.secondaryText)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                IndicatorTrendChart(
                    metric: metric,
                    days: model.days,
                    selectedDate: selectedDate,
                    tooltip: tooltip(metric, model: model),
                    onSelect: selectDay
                )
                .frame(height: 168)
                xLabels(model.days)
            }
            comparisonRows(metric, model: model)
            Button { openDetail(metric) } label: {
                HStack {
                    Text(detailTitle(metric))
                        .font(.system(size: 16, weight: .semibold))
                    Spacer()
                    Image(systemName: "chevron.right")
                        .font(.system(size: 15, weight: .semibold))
                }
                .foregroundStyle(MetricDetailStyle.link)
                .padding(.horizontal, 16)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(RoundedRectangle(cornerRadius: 13, style: .continuous).fill(Color(red: 23 / 255, green: 52 / 255, blue: 81 / 255)))
            }
            .buttonStyle(.plain)
        }
        .padding(.bottom, 8)
    }

    private func comparisonRows(_ metric: IndicatorMetric, model: MetricPresentation) -> some View {
        VStack(spacing: 6) {
            comparisonLine(L10n.Indicators.averagePeriod, format(metric, model.summary.average, model.summary.averageSecondary))
            comparisonLine(previousTitle, format(metric, model.comparison.previousAverage, model.comparison.previousSecondary))
            if model.comparison.enoughData, let delta = model.comparison.delta {
                comparisonLine(L10n.Indicators.change, delta == 0 ? L10n.Indicators.noChange : formatDelta(metric, delta, model.comparison.deltaSecondary))
            } else {
                Text(L10n.Indicators.notEnoughCompare)
                    .font(.system(size: 13))
                    .foregroundStyle(tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }

    private func comparisonLine(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(MetricDetailStyle.secondaryText)
            Spacer()
            Text(value).foregroundStyle(.white).monospacedDigit()
        }
        .font(.system(size: 15, weight: .medium))
    }

    @ViewBuilder
    private func miniChart(_ metric: IndicatorMetric, days: [IndicatorDayValue]) -> some View {
        if metric == .steps || metric == .sleep {
            IndicatorBars(days: days, color: color(metric), selectedDate: nil)
        } else {
            DashboardSparkline(
                values: days.compactMap(\.value),
                secondary: metric == .pressure ? days.compactMap(\.secondary) : [],
                color: color(metric),
                secondaryColor: MetricDetailStyle.secondary(.bloodPressure)
            )
        }
    }

    private func presentation(_ metric: IndicatorMetric) -> MetricPresentation {
        let days = dayValues(metric)
        let summary = IndicatorPresentationLogic.summary(days, periodDays: service.period.dayCount)
        let previous = IndicatorPresentationLogic.summary(previousValues(metric), periodDays: service.period.dayCount)
        let comparison = IndicatorPresentationLogic.comparison(
            current: summary,
            previous: previous,
            minimumCoverage: IndicatorPresentationLogic.minimumCoverage(periodDays: service.period.dayCount, metric: metric)
        )
        return MetricPresentation(
            days: days,
            summary: summary,
            comparison: comparison,
            valueText: format(metric, summary.average, summary.averageSecondary),
            unit: unit(metric)
        )
    }

    private func dayValues(_ metric: IndicatorMetric) -> [IndicatorDayValue] {
        aligned(metric, series: series(metric), start: service.rangeStart, end: service.rangeEnd)
    }

    private func previousValues(_ metric: IndicatorMetric) -> [IndicatorDayValue] {
        let previous = IndicatorPresentationLogic.previousWindow(days: service.period.dayCount, endingOn: service.rangeEnd, calendar: calendar)
        return aligned(metric, series: previousSeries(metric), start: previous.start, end: previous.end)
    }

    private func aligned(_ metric: IndicatorMetric, series: [IndicatorDayPoint], start: Date, end: Date) -> [IndicatorDayValue] {
        var values: [Date: (Double, Double?)] = [:]
        for point in series where point.value > 0 || (metric == .steps && point.value == 0 && point.valueSecondary != nil) {
            values[calendar.startOfDay(for: point.date)] = (point.value, point.valueSecondary)
        }
        if metric == .steps {
            for point in series where point.value > 0 {
                values[calendar.startOfDay(for: point.date)] = (point.value, nil)
            }
        }
        return IndicatorPresentationLogic.alignedDays(
            start: start,
            end: end,
            values: values,
            keepZero: false,
            calendar: calendar
        )
    }

    private func series(_ metric: IndicatorMetric) -> [IndicatorDayPoint] {
        switch metric {
        case .hrv:
            let window = HRVHistoryLogic.window(days: service.period.dayCount, endingOn: service.rangeEnd, calendar: calendar)
            return HRVHistoryLogic.daily(HRVHistoryLogic.samples(hrv.samples, in: window), calendar: calendar).map {
                IndicatorDayPoint(dayKey: "", date: $0.day, value: $0.average, valueSecondary: nil)
            }
        case .sleep:
            return sleepSeries(start: service.rangeStart, end: service.rangeEnd)
        default:
            return service.cards.first { $0.kind == indicatorKind(metric) }?.series ?? []
        }
    }

    private func previousSeries(_ metric: IndicatorMetric) -> [IndicatorDayPoint] {
        let previous = IndicatorPresentationLogic.previousWindow(days: service.period.dayCount, endingOn: service.rangeEnd, calendar: calendar)
        switch metric {
        case .hrv:
            let window = HRVHistoryLogic.window(days: service.period.dayCount, endingOn: previous.end, calendar: calendar)
            return HRVHistoryLogic.daily(HRVHistoryLogic.samples(hrv.samples, in: window), calendar: calendar).map {
                IndicatorDayPoint(dayKey: "", date: $0.day, value: $0.average, valueSecondary: nil)
            }
        case .sleep:
            return sleepSeries(start: previous.start, end: previous.end)
        default:
            return service.previousDays[indicatorKind(metric).metricKey] ?? []
        }
    }

    private func sleepSeries(start: Date, end: Date) -> [IndicatorDayPoint] {
        var points: [IndicatorDayPoint] = []
        var day = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        while day <= last {
            if let minutes = sleepStore.sessions(on: day).first?.totalMinutes, minutes > 0 {
                points.append(IndicatorDayPoint(dayKey: "", date: day, value: Double(minutes), valueSecondary: nil))
            }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        }
        return points
    }

    private func format(_ metric: IndicatorMetric, _ value: Double?, _ secondary: Double?) -> String {
        guard let value else { return "—" }
        switch metric {
        case .pulse: return "\(Int(value.rounded()))"
        case .oxygen: return "\(Int(value.rounded()))"
        case .temperature: return MetricDetailFormat.number(value, kind: .temperature)
        case .pressure:
            guard let secondary else { return "\(Int(value.rounded()))" }
            return "\(Int(value.rounded()))/\(Int(secondary.rounded()))"
        case .hrv: return "\(Int(value.rounded()))"
        case .steps: return MetricDetailFormat.number(value, kind: .steps)
        case .sleep: return SleepFormat.duration(Int(value.rounded()))
        }
    }

    private func formatDelta(_ metric: IndicatorMetric, _ delta: Double, _ secondary: Double?) -> String {
        let sign = delta > 0 ? "+" : "−"
        let magnitude = abs(delta)
        switch metric {
        case .sleep:
            return "\(sign)\(SleepFormat.duration(Int(magnitude.rounded())))"
        case .pressure:
            let other = secondary.map { "\(sign)\(Int(abs($0).rounded()))" } ?? ""
            return "\(sign)\(Int(magnitude.rounded()))/\(other)"
        case .temperature:
            return "\(sign)\(MetricDetailFormat.number(magnitude, kind: .temperature))"
        case .steps:
            return "\(sign)\(MetricDetailFormat.number(magnitude, kind: .steps))"
        default:
            return "\(sign)\(Int(magnitude.rounded()))"
        }
    }

    private func tooltip(_ metric: IndicatorMetric, model: MetricPresentation) -> String? {
        guard let selectedDate, let day = model.days.first(where: { calendar.isDate($0.date, inSameDayAs: selectedDate) }), let value = day.value else { return nil }
        let date = shortDay(day.date)
        return "\(date) · \(format(metric, value, day.secondary)) \(unit(metric) ?? "")"
    }

    private func xLabels(_ days: [IndicatorDayValue]) -> some View {
        let marks: [Int]
        if days.count <= 7 {
            marks = Array(days.indices)
        } else if days.count <= 31 {
            marks = [0, 6, 13, 20, days.count - 1]
        } else {
            marks = [0, days.count / 3, (days.count * 2) / 3, days.count - 1]
        }
        return HStack {
            ForEach(marks, id: \.self) { index in
                Text(days.indices.contains(index) ? shortDay(days[index].date) : "")
                    .font(.system(size: 11))
                    .foregroundStyle(tertiary)
                    .frame(maxWidth: .infinity)
            }
        }
    }

    private func shortDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = MetricDetailFormat.locale
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        return formatter.string(from: date)
    }

    private var previousTitle: String {
        String(format: L10n.Indicators.previousPeriod, service.period.dayCount)
    }

    private func unit(_ metric: IndicatorMetric) -> String? {
        switch metric {
        case .pulse: return L10n.Pulse.bpmUnit
        case .oxygen: return "%"
        case .temperature: return L10n.Indicators.unit(for: .temperature)
        case .pressure: return L10n.Indicators.unit(for: .bloodPressure)
        case .hrv: return L10n.HRV.unit
        case .steps: return nil
        case .sleep: return nil
        }
    }

    private func title(_ metric: IndicatorMetric) -> String {
        switch metric {
        case .pulse: return L10n.Indicators.title(for: .heartRate)
        case .oxygen: return L10n.Indicators.title(for: .spo2)
        case .temperature: return L10n.Indicators.title(for: .temperature)
        case .pressure: return L10n.Indicators.title(for: .bloodPressure)
        case .hrv: return "HRV"
        case .steps: return L10n.Indicators.title(for: .steps)
        case .sleep: return L10n.Indicators.title(for: .sleep)
        }
    }

    private func icon(_ metric: IndicatorMetric) -> String {
        switch metric {
        case .pulse: return "heart.fill"
        case .oxygen: return "drop"
        case .temperature: return "thermometer.medium"
        case .pressure: return "waveform.path.ecg"
        case .hrv: return "heart.text.square"
        case .steps: return "figure.walk"
        case .sleep: return "moon.fill"
        }
    }

    private func color(_ metric: IndicatorMetric) -> Color {
        switch metric {
        case .pulse: return MetricDetailStyle.primary(.pulse)
        case .oxygen: return MetricDetailStyle.primary(.spo2)
        case .temperature: return MetricDetailStyle.primary(.temperature)
        case .pressure: return MetricDetailStyle.primary(.bloodPressure)
        case .hrv: return MetricDetailStyle.primary(.hrv)
        case .steps: return MetricDetailStyle.primary(.steps)
        case .sleep: return Color(red: 132 / 255, green: 159 / 255, blue: 255 / 255)
        }
    }

    private func indicatorKind(_ metric: IndicatorMetric) -> IndicatorKind {
        switch metric {
        case .pulse: return .heartRate
        case .oxygen: return .spo2
        case .temperature: return .temperature
        case .pressure: return .bloodPressure
        case .steps: return .steps
        case .sleep, .hrv: return .sleep
        }
    }

    private func detailTitle(_ metric: IndicatorMetric) -> String {
        switch metric {
        case .pulse: return L10n.Indicators.morePulse
        case .oxygen: return L10n.Indicators.moreOxygen
        case .temperature: return L10n.Indicators.moreTemperature
        case .pressure: return L10n.Indicators.morePressure
        case .hrv: return L10n.Indicators.moreHRV
        case .steps: return L10n.Indicators.moreSteps
        case .sleep: return L10n.Indicators.moreSleep
        }
    }

    private func openDetail(_ metric: IndicatorMetric) {
        let period: PulsePeriod = service.period == .days7 ? .week : .month
        let day = selectedDate ?? service.rangeEnd
        switch metric {
        case .pulse:
            router?.push(.pulse, initialPeriod: period)
        case .oxygen, .temperature, .pressure, .steps:
            let route = AppRoute.MetricRoute(rawValue: indicatorKind(metric).rawValue) ?? .steps
            router?.push(.metric(route), initialPeriod: period)
        case .hrv:
            router?.push(.hrv, initialPeriod: period)
        case .sleep:
            router?.push(.sleep)
        }
        _ = day
    }

    private func selectDay(_ date: Date) {
        guard selectedDate != date else { return }
        selectedDate = date
        if lastHaptic != date {
            lastHaptic = date
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func shift(_ direction: Int) {
        guard direction < 0 || IndicatorPresentationLogic.canMoveForward(end: service.rangeEnd, today: Date(), calendar: calendar) else { return }
        let next = IndicatorPresentationLogic.shiftEnd(service.rangeEnd, days: service.period.dayCount, by: direction, calendar: calendar)
        selectedDate = nil
        Task { await service.setRangeEnd(IndicatorPresentationLogic.clampedEnd(next, today: Date(), calendar: calendar)) }
    }

    private func reload() async {
        sleepSync.loadLatestStoredSleepForHome()
        hrv.reload()
        loadSleepDays()
        await service.refreshIfStale()
    }

    private func loadSleepDays() {
        let previous = IndicatorPresentationLogic.previousWindow(days: service.period.dayCount, endingOn: service.rangeEnd, calendar: calendar)
        var day = previous.start
        while day <= service.rangeEnd {
            sleepStore.load(day)
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        }
    }
}

private struct MetricPresentation {
    var days: [IndicatorDayValue]
    var summary: IndicatorPeriodSummary
    var comparison: IndicatorComparison
    var valueText: String
    var unit: String?
}

struct IndicatorBars: View {
    let days: [IndicatorDayValue]
    let color: Color
    let selectedDate: Date?

    var body: some View {
        let maxValue = max(days.compactMap(\.value).max() ?? 1, 1)
        HStack(alignment: .bottom, spacing: 2) {
            ForEach(days) { day in
                let selected = selectedDate.map { Calendar.current.isDate($0, inSameDayAs: day.date) } ?? false
                RoundedRectangle(cornerRadius: 2, style: .continuous)
                    .fill(color.opacity(day.value == nil ? 0.12 : (selected || selectedDate == nil ? 0.9 : 0.35)))
                    .frame(height: day.value.map { max(3, 36 * CGFloat($0 / maxValue)) } ?? 3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
            }
        }
    }
}

struct IndicatorTrendChart: View {
    let metric: IndicatorMetric
    let days: [IndicatorDayValue]
    let selectedDate: Date?
    let tooltip: String?
    let onSelect: (Date) -> Void

    var body: some View {
        GeometryReader { geo in
            let plot = CGRect(x: 0, y: 28, width: max(1, geo.size.width - 36), height: max(1, geo.size.height - 52))
            let values = days.compactMap(\.value)
            let axis = axisRange(values + days.compactMap(\.secondary))
            ZStack(alignment: .topLeading) {
                Path { path in
                    for tick in 0..<4 {
                        let y = plot.minY + plot.height * CGFloat(tick) / 3
                        path.move(to: CGPoint(x: plot.minX, y: y))
                        path.addLine(to: CGPoint(x: plot.maxX, y: y))
                    }
                }
                .stroke(MetricDetailStyle.grid, style: StrokeStyle(lineWidth: 0.6, dash: [3, 4]))
                if metric == .steps || metric == .sleep {
                    bars(in: plot, axis: axis)
                } else {
                    line(days.compactMap { day in day.value.map { (day.date, $0) } }, in: plot, axis: axis, color: lineColor)
                    if metric == .pressure {
                        line(days.compactMap { day in day.secondary.map { (day.date, $0) } }, in: plot, axis: axis, color: MetricDetailStyle.secondary(.bloodPressure))
                    }
                }
                if let selectedDate, let index = days.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: selectedDate) }) {
                    let x = xPosition(index, width: plot.width)
                    Path { path in
                        path.move(to: CGPoint(x: x, y: plot.minY))
                        path.addLine(to: CGPoint(x: x, y: plot.maxY))
                    }
                    .stroke(Color.white.opacity(0.7), lineWidth: 1)
                }
                if let tooltip {
                    Text(tooltip)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 9).fill(Color.black.opacity(0.45)))
                        .overlay(RoundedRectangle(cornerRadius: 9).stroke(MetricDetailStyle.divider, lineWidth: 0.5))
                        .position(x: tooltipX(plot: plot, width: geo.size.width), y: 12)
                }
                ChartScrubOverlay { x in
                    let dates = days.map(\.date)
                    let fraction = plot.width > 0 ? Double(x / plot.width) : 0
                    let index = min(days.count - 1, max(0, Int((fraction * Double(max(days.count - 1, 1))).rounded())))
                    if days.indices.contains(index), days[index].value != nil || metric == .steps || metric == .sleep {
                        onSelect(dates[index])
                    } else if let nearest = nearestPresent(to: index) {
                        onSelect(days[nearest].date)
                    }
                }
                .frame(width: plot.width, height: geo.size.height)
            }
        }
    }

    private var lineColor: Color {
        switch metric {
        case .pulse: return MetricDetailStyle.primary(.pulse)
        case .oxygen: return MetricDetailStyle.primary(.spo2)
        case .temperature: return MetricDetailStyle.primary(.temperature)
        case .pressure: return MetricDetailStyle.primary(.bloodPressure)
        case .hrv: return MetricDetailStyle.primary(.hrv)
        case .steps: return MetricDetailStyle.primary(.steps)
        case .sleep: return Color(red: 132 / 255, green: 159 / 255, blue: 255 / 255)
        }
    }

    private func bars(in plot: CGRect, axis: (Double, Double)) -> some View {
        let slot = plot.width / CGFloat(max(days.count, 1))
        return ForEach(Array(days.enumerated()), id: \.offset) { index, day in
            if let value = day.value, value > 0 {
                let height = plot.height * CGFloat((value - axis.0) / max(axis.1 - axis.0, 0.001))
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(lineColor.opacity(selectedDate.map { Calendar.current.isDate($0, inSameDayAs: day.date) } ?? false ? 1 : 0.45))
                    .frame(width: max(2, slot - 3), height: max(3, height))
                    .position(x: plot.minX + slot * (CGFloat(index) + 0.5), y: plot.maxY - max(3, height) / 2)
            }
        }
    }

    private func line(_ points: [(Date, Double)], in plot: CGRect, axis: (Double, Double), color: Color) -> some View {
        Path { path in
            var started = false
            var previous: Date?
            for point in points {
                guard let index = days.firstIndex(where: { $0.date == point.0 }) else { continue }
                let cg = CGPoint(
                    x: xPosition(index, width: plot.width),
                    y: plot.maxY - plot.height * CGFloat((point.1 - axis.0) / max(axis.1 - axis.0, 0.001))
                )
                if let previous, point.0.timeIntervalSince(previous) > 36 * 3600 {
                    started = false
                }
                if started { path.addLine(to: cg) } else { path.move(to: cg); started = true }
                previous = point.0
            }
        }
        .stroke(color, style: StrokeStyle(lineWidth: 2.1, lineCap: .round, lineJoin: .round))
    }

    private func axisRange(_ values: [Double]) -> (Double, Double) {
        guard let minV = values.min(), let maxV = values.max() else { return (0, 1) }
        if metric == .oxygen { return (min(94, minV), 100) }
        if minV == maxV { return (minV - 1, maxV + 1) }
        let pad = (maxV - minV) * 0.12
        return (metric == .steps || metric == .sleep ? 0 : minV - pad, maxV + pad)
    }

    private func xPosition(_ index: Int, width: CGFloat) -> CGFloat {
        guard days.count > 1 else { return width / 2 }
        return width * CGFloat(index) / CGFloat(days.count - 1)
    }

    private func tooltipX(plot: CGRect, width: CGFloat) -> CGFloat {
        guard let selectedDate, let index = days.firstIndex(where: { Calendar.current.isDate($0.date, inSameDayAs: selectedDate) }) else { return width / 2 }
        return min(width - 70, max(70, xPosition(index, width: plot.width)))
    }

    private func nearestPresent(to index: Int) -> Int? {
        days.indices.filter { days[$0].value != nil }.min { abs($0 - index) < abs($1 - index) }
    }
}
#endif
