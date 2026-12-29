#if TAMYRFLOW_BETA
import Auth
import Supabase
import SwiftUI
import UIKit
import VeepooBleSDK

struct BetaDashboardView: View {
    @ObservedObject var indicators: IndicatorsService
    @EnvironmentObject private var vm: BluetoothViewModel
    @EnvironmentObject private var auth: AuthService
    @EnvironmentObject private var language: LanguageStore
    @EnvironmentObject private var goals: GoalsService
    @Environment(\.appRouter) private var router
    @Environment(\.currentTab) private var tab
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ObservedObject private var metricSync = MetricHistorySyncService.shared
    @ObservedObject private var sleepSync = BetaSleepSyncService.shared
    @ObservedObject private var watchSync = WatchFullSyncService.shared
    @ObservedObject private var hrv = HRVHistoryStore.shared
    @ObservedObject private var sleepStore = SleepHistoryStore.shared
    @ObservedObject private var notifications = AppNotificationsStore.shared

    @State private var today = Date()
    @State private var pulseSelection: String?
    @State private var activityPeriod: DashboardActivityPeriod = .week
    @State private var activityEnd = Calendar.current.startOfDay(for: Date())
    @State private var selectedBarID: String?
    @State private var stepSamples: [DashboardStepSample] = []
    @State private var showCalendar = false
    @State private var lastHaptic: String?

    private var calendar: Calendar { .current }

    var body: some View {
        let _ = language.revision
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header
                watchRow
                divider
                pulseSection
                metricGrid
                divider
                hrvRow
                divider
                sleepRow
                divider
                activitySection
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 12)
        }
        .background { MetricDetailStyle.background }
        .overlay(alignment: .top) {
            MetricDetailStyle.backgroundTop
                .frame(height: 0)
                .background(MetricDetailStyle.backgroundTop)
                .ignoresSafeArea(edges: .top)
                .allowsHitTesting(false)
        }
        .task {
            metricSync.loadCache()
            hrv.reload()
            sleepSync.loadLatestStoredSleepForHome()
            await goals.refreshIfStale()
            await indicators.refreshIfStale()
            await loadSteps()
        }
        .onChange(of: watchSync.finishedAt) { _, _ in
            Task {
                await indicators.refresh()
                await loadSteps()
            }
        }
        .onReturnToRoot(.home) {
            sleepSync.loadLatestStoredSleepForHome()
            Task { await indicators.refreshIfStale() }
        }
        .refreshOnReturn {
            today = Date()
            Task { await indicators.refreshIfDayChanged() }
        }
        .refreshable {
            vm.healthService.dismissMeasurementOverlay()
            await vm.performPullToRefresh(auth: auth)
            await indicators.refresh()
            await loadSteps()
        }
        .sheet(isPresented: $showCalendar) { calendarSheet }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                BrandLogoMark()
                Text("TAMYR FLOW")
                    .font(.system(size: 21, weight: .bold))
                    .foregroundStyle(.white)
                Spacer()
                Button { router?.push(.notifications) } label: {
                    ZStack(alignment: .topTrailing) {
                        Image(systemName: "bell")
                            .font(.system(size: 22, weight: .regular))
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
            Text(MetricDetailFormat.dayTitle(today, today: today, calendar: calendar))
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
        }
    }

    private var watchRow: some View {
        Button { router?.push(.myWatch) } label: {
            HStack(spacing: 12) {
                Image(systemName: "applewatch")
                    .font(.system(size: 30, weight: .regular))
                    .foregroundStyle(.white)
                    .frame(width: 36)
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Circle().fill(watchTint).frame(width: 7, height: 7)
                        Text(watchTitle)
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                    }
                    Text(syncText)
                        .font(.system(size: 13))
                        .foregroundStyle(MetricDetailStyle.secondaryText)
                        .lineLimit(1)
                }
                Spacer()
                if watchSync.isRunning {
                    ProgressView().tint(.white)
                } else if let battery = batteryPercent {
                    HStack(spacing: 4) {
                        Image(systemName: batteryIcon(battery))
                        Text("\(battery)%")
                            .monospacedDigit()
                    }
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(batteryColor(battery))
                }
            }
            .frame(minHeight: 64)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }

    private var pulseSection: some View {
        let points = pulsePoints
        let selected = points.first { $0.id == pulseSelection } ?? points.last
        return VStack(alignment: .leading, spacing: 8) {
            Button { router?.push(.pulse) } label: {
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 6) {
                        Image(systemName: "heart.fill").foregroundStyle(MetricDetailStyle.primary(.pulse))
                        Text(L10n.Home.pulse)
                            .font(.system(size: 17, weight: .medium))
                            .foregroundStyle(.white)
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(selected.map { MetricDetailFormat.number($0.value, kind: .pulse) } ?? pulseFallback)
                            .font(.system(size: 40, weight: .bold))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                            .contentTransition(reduceMotion ? .identity : .numericText())
                        Text(L10n.Pulse.bpmUnit)
                            .font(.system(size: 18, weight: .semibold))
                            .foregroundStyle(MetricDetailStyle.primary(.pulse))
                    }
                    Text(pulseTime(selected?.date))
                        .font(.system(size: 14))
                        .foregroundStyle(MetricDetailStyle.secondaryText)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .buttonStyle(.plain)
            if points.isEmpty {
                Text(L10n.Home.noData)
                    .font(.system(size: 14))
                    .foregroundStyle(MetricDetailStyle.tertiaryText)
                    .frame(maxWidth: .infinity, minHeight: 80, alignment: .leading)
            } else {
                MetricLineChart(
                    kind: .pulse,
                    points: points,
                    period: .day,
                    windowStart: calendar.startOfDay(for: today),
                    windowEnd: calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today,
                    selectedID: pulseSelection ?? points.last?.id,
                    height: 140,
                    onSelect: selectPulse
                )
                if pulseSelection != nil, pulseSelection != points.last?.id {
                    Button(L10n.MetricDetail.backToLatest) { pulseSelection = nil }
                        .font(.system(size: 14, weight: .medium))
                        .foregroundStyle(MetricDetailStyle.link)
                }
            }
        }
    }

    private var metricGrid: some View {
        let columns = dynamicTypeSize.isAccessibilitySize
            ? [GridItem(.flexible())]
            : [GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: columns, spacing: 0) {
            metricCell(.spo2, title: L10n.Home.oxygen, icon: "drop.fill", route: .metric(.spo2))
            metricCell(.temperature, title: L10n.Home.temperature, icon: "thermometer.medium", route: .metric(.temperature))
            metricCell(.bloodPressure, title: L10n.Home.pressure, icon: "waveform.path.ecg", route: .metric(.bloodPressure))
            stepsCell
        }
        .overlay { gridDividers }
    }

    private func metricCell(_ kind: MetricDetailKind, title: String, icon: String, route: AppRoute) -> some View {
        let sample = latest(kind)
        return Button { router?.push(route) } label: {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Image(systemName: icon).foregroundStyle(MetricDetailStyle.primary(kind))
                    Text(title).font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                }
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(metricValue(kind, sample))
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(kind == .spo2 ? "%" : MetricDetailFormat.unit(kind))
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(MetricDetailStyle.primary(kind))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
                DashboardSparkline(
                    values: sparkValues(kind),
                    secondary: kind == .bloodPressure ? sparkSecondary : [],
                    color: MetricDetailStyle.primary(kind),
                    secondaryColor: MetricDetailStyle.secondary(kind)
                )
                .frame(height: 34)
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        }
        .buttonStyle(.plain)
    }

    private var stepsCell: some View {
        let steps = todaySteps
        let goal = stepGoal
        return Button { router?.push(.metric(.steps)) } label: {
            HStack(alignment: .center) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "figure.walk").foregroundStyle(MetricDetailStyle.primary(.steps))
                        Text(L10n.Home.steps).font(.system(size: 15, weight: .medium)).foregroundStyle(.white)
                    }
                    Text(steps.map { MetricDetailFormat.number(Double($0), kind: .steps) } ?? "—")
                        .font(.system(size: 28, weight: .semibold))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                    if let goal, let steps {
                        Text(String(format: L10n.Home.stepsOf, MetricDetailFormat.number(goal, kind: .steps)))
                            .font(.system(size: 13))
                            .foregroundStyle(MetricDetailStyle.secondaryText)
                    } else if steps == nil {
                        Text(L10n.Home.noData)
                            .font(.system(size: 13))
                            .foregroundStyle(MetricDetailStyle.tertiaryText)
                    }
                }
                Spacer(minLength: 4)
                if let goal, let steps, let percent = DashboardActivityLogic.goalPercent(steps: steps, goal: goal) {
                    ZStack {
                        Circle().stroke(MetricDetailStyle.segmentBackground, lineWidth: 5)
                        Circle()
                            .trim(from: 0, to: DashboardActivityLogic.goalFill(steps: steps, goal: goal))
                            .stroke(MetricDetailStyle.primary(.steps), style: StrokeStyle(lineWidth: 5, lineCap: .round))
                            .rotationEffect(.degrees(-90))
                        Text(percent)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                    }
                    .frame(width: 52, height: 52)
                }
            }
            .padding(.vertical, 12)
            .padding(.horizontal, 8)
            .frame(maxWidth: .infinity, minHeight: 112, alignment: .topLeading)
        }
        .buttonStyle(.plain)
    }

    private var hrvRow: some View {
        Button { router?.push(.hrv) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "waveform.path.ecg").foregroundStyle(MetricDetailStyle.primary(.hrv))
                        Text(L10n.HRV.title).font(.system(size: 16, weight: .medium)).foregroundStyle(.white)
                        Text("HRV")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(MetricDetailStyle.primary(.hrv))
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(hrv.latest.map { MetricDetailFormat.number($0.value, kind: .hrv) } ?? "—")
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white)
                            .monospacedDigit()
                        Text(L10n.HRV.unit)
                            .font(.system(size: 15, weight: .semibold))
                            .foregroundStyle(MetricDetailStyle.primary(.hrv))
                    }
                }
                Spacer()
                if hrv.samples.count > 1 {
                    DashboardSparkline(
                        values: DashboardActivityLogic.sparkline(hrv.samples.suffix(24).map(\.value)),
                        color: MetricDetailStyle.primary(.hrv)
                    )
                    .frame(width: 108, height: 50)
                }
            }
            .frame(minHeight: 88)
        }
        .buttonStyle(.plain)
    }

    private var sleepRow: some View {
        Button { router?.push(.sleep) } label: {
            HStack {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(spacing: 6) {
                        Image(systemName: "moon.fill").foregroundStyle(Color(red: 132 / 255, green: 159 / 255, blue: 255 / 255))
                        Text(L10n.Home.sleep).font(.system(size: 16, weight: .medium)).foregroundStyle(.white)
                    }
                    if let sleep = sleepSync.homeSleep {
                        Text(SleepFormat.duration(sleep.minutes))
                            .font(.system(size: 28, weight: .semibold))
                            .foregroundStyle(.white)
                        Text(sleepCaption(sleep))
                            .font(.system(size: 14))
                            .foregroundStyle(MetricDetailStyle.secondaryText)
                    } else {
                        Text("—").font(.system(size: 28, weight: .semibold)).foregroundStyle(.white)
                        Text(L10n.Home.noData).font(.system(size: 14)).foregroundStyle(MetricDetailStyle.tertiaryText)
                    }
                }
                Spacer()
                if let spans = sleepSpans, !spans.isEmpty {
                    DashboardSleepMiniChart(spans: spans)
                        .frame(width: 108, height: 50)
                }
            }
            .frame(minHeight: 88)
        }
        .buttonStyle(.plain)
    }

    private var activitySection: some View {
        let bars = activityBars
        let selected = bars.first { $0.id == selectedBarID } ?? bars.first { $0.id == DashboardActivityLogic.defaultSelection(bars: bars, today: today, calendar: calendar) }
        return VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Home.activity)
                .font(.system(size: 28, weight: .bold))
                .foregroundStyle(.white)
            MetricPeriodSelector(period: pulsePeriod, reduceMotion: reduceMotion) { next in
                activityPeriod = dashboardPeriod(next)
                selectedBarID = nil
                Task { await loadSteps() }
            }
            MetricDateNavigator(
                title: activityDateTitle,
                canForward: DashboardActivityLogic.canMoveForward(end: activityEnd, today: today, calendar: calendar),
                onBack: { shiftActivity(-1) },
                onForward: { shiftActivity(1) },
                onCalendar: { showCalendar = true }
            )
            VStack(spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(selectedNumber(selected))
                        .font(.system(size: 44, weight: .bold))
                        .foregroundStyle(.white)
                        .monospacedDigit()
                    if selected?.steps != nil {
                        Text(stepWord(selected?.steps))
                            .font(.system(size: 22, weight: .semibold))
                            .foregroundStyle(MetricDetailStyle.primary(.steps))
                    }
                }
                Text(selectedCaption(selected))
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(MetricDetailStyle.secondaryText)
            }
            .frame(maxWidth: .infinity)
            if activityPeriod == .day, bars.isEmpty {
                dayFallback
            } else if bars.allSatisfy({ $0.steps == nil }) {
                Text(L10n.Home.noActivityData)
                    .font(.system(size: 14))
                    .foregroundStyle(MetricDetailStyle.tertiaryText)
                    .frame(maxWidth: .infinity, minHeight: 120)
            } else {
                InteractiveStepsChart(bars: bars, selectedID: selected?.id, labels: activityLabels, onSelect: selectBar)
            }
            HStack {
                Text(periodTotalTitle)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(MetricDetailStyle.secondaryText)
                Spacer()
                Text(periodTotalText)
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(.white)
                    .monospacedDigit()
            }
            if activityPeriod == .day, calendar.isDateInToday(activityEnd), let activity = metricSync.todayActivity {
                HStack {
                    if let km = activity.distanceKm {
                        Text("\(MetricDetailFormat.number(km, kind: .temperature)) \(L10n.Home.distanceUnit)")
                    }
                    Spacer()
                    if let kcal = activity.caloriesKcal {
                        Text("\(Int(kcal.rounded())) \(L10n.Home.calorieUnit)")
                    }
                }
                .font(.system(size: 14))
                .foregroundStyle(MetricDetailStyle.secondaryText)
            }
            divider
            Button { openSteps() } label: {
                Text(L10n.Home.stepsDetails)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(MetricDetailStyle.link)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .buttonStyle(.plain)
        }
    }

    private var divider: some View {
        Rectangle().fill(MetricDetailStyle.divider).frame(height: 0.5)
    }

    private var gridDividers: some View {
        GeometryReader { geo in
            if !dynamicTypeSize.isAccessibilitySize {
                Path { path in
                    path.move(to: CGPoint(x: geo.size.width / 2, y: 0))
                    path.addLine(to: CGPoint(x: geo.size.width / 2, y: geo.size.height))
                    path.move(to: CGPoint(x: 0, y: geo.size.height / 2))
                    path.addLine(to: CGPoint(x: geo.size.width, y: geo.size.height / 2))
                }
                .stroke(MetricDetailStyle.divider, lineWidth: 0.5)
            }
        }
        .allowsHitTesting(false)
    }

    private var calendarSheet: some View {
        DatePicker(
            L10n.MetricDetail.pickDate,
            selection: Binding(
                get: { activityEnd },
                set: { activityEnd = DashboardActivityLogic.clampedEnd($0, today: today, calendar: calendar); selectedBarID = nil }
            ),
            in: ...Date(),
            displayedComponents: .date
        )
        .datePickerStyle(.graphical)
        .padding()
        .presentationDetents([.medium])
        .onChange(of: activityEnd) { _, _ in Task { await loadSteps() } }
    }

    private var pulsePoints: [MetricPlotPoint] {
        let start = calendar.startOfDay(for: today)
        let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        let samples = indicators.recentSamples.filter { $0.metric == "heart_rate" && $0.recordedAt >= start && $0.recordedAt < end }
            .map { MetricSample(id: "\($0.recordedAt.timeIntervalSince1970)", date: $0.recordedAt, value: $0.value, secondary: nil) }
        return MetricDetailLogic.plotPoints(samples, kind: .pulse, period: .day, calendar: calendar)
    }

    private var pulseFallback: String {
        if let sample = latest(.pulse) { return MetricDetailFormat.number(sample.value, kind: .pulse) }
        return "—"
    }

    private func latest(_ kind: MetricDetailKind) -> DashboardRecentSample? {
        let key = metricKey(kind)
        if let sample = indicators.recentSamples.last(where: { $0.metric == key }) { return sample }
        if let local = metricSync.latest[key] {
            return DashboardRecentSample(metric: key, value: local.value, secondary: local.secondary, recordedAt: local.recordedAt)
        }
        return nil
    }

    private func metricKey(_ kind: MetricDetailKind) -> String {
        switch kind {
        case .pulse: return "heart_rate"
        case .spo2: return "spo2"
        case .temperature: return "temperature"
        case .bloodPressure: return "blood_pressure"
        case .hrv: return "hrv"
        case .steps: return "steps"
        }
    }

    private func metricValue(_ kind: MetricDetailKind, _ sample: DashboardRecentSample?) -> String {
        guard let sample else { return "—" }
        if kind == .bloodPressure, let secondary = sample.secondary {
            return "\(Int(sample.value.rounded()))/\(Int(secondary.rounded()))"
        }
        if kind == .spo2 { return DashboardActivityLogic.oxygenParts(sample.value).number }
        return MetricDetailFormat.number(sample.value, kind: kind)
    }

    private func sparkValues(_ kind: MetricDetailKind) -> [Double] {
        let values = indicators.recentSamples.filter { $0.metric == metricKey(kind) }.map(\.value)
        if !values.isEmpty { return DashboardActivityLogic.sparkline(values) }
        let series = indicators.cards.first { $0.kind.metricKey == metricKey(kind) }?.series.map(\.value).filter { $0 > 0 } ?? []
        return DashboardActivityLogic.sparkline(series)
    }

    private var sparkSecondary: [Double] {
        DashboardActivityLogic.sparkline(indicators.recentSamples.filter { $0.metric == "blood_pressure" }.compactMap(\.secondary))
    }

    private var todaySteps: Int? {
        if let live = vm.healthService.todaySteps { return live }
        if let cached = metricSync.todayActivity?.steps { return cached }
        return nil
    }

    private var stepGoal: Double? {
        if let goal = goals.goals.first(where: { $0.category == .steps && $0.isActive }), goal.targetValue > 0 {
            return goal.targetValue
        }
        if let target = Double(vm.targetSteps), target > 0 { return target }
        return nil
    }

    private var activityBars: [DashboardStepBar] {
        switch activityPeriod {
        case .day:
            let local = localHourBars
            if !local.isEmpty { return local }
            let hours = DashboardActivityLogic.hourBars(samples: stepSamples, day: activityEnd, today: today, now: Date(), calendar: calendar)
            if !hours.isEmpty { return hours }
            return []
        case .week:
            return DashboardActivityLogic.dayBars(
                days: DashboardActivityLogic.weekDays(endingOn: activityEnd, calendar: calendar),
                totals: dailyTotals,
                today: today,
                calendar: calendar
            )
        case .month:
            return DashboardActivityLogic.dayBars(
                days: DashboardActivityLogic.monthDays(containing: activityEnd, calendar: calendar),
                totals: dailyTotals,
                today: today,
                calendar: calendar
            )
        }
    }

    private var localHourBars: [DashboardStepBar] {
        let table = vm.bleService.connectedDevice?.deviceAddress ?? vm.bleService.pairedDeviceAddress
        guard let table, !table.isEmpty else { return [] }
        let blocks = DashboardStepLocalReader.blocks(on: activityEnd, tableID: table, calendar: calendar)
        return DashboardActivityLogic.hourBarsFromIntervals(blocks, day: activityEnd, today: today, now: Date(), calendar: calendar)
    }

    private var dailyTotals: [Date: Double] {
        var totals: [Date: Double] = [:]
        for sample in stepSamples {
            let day = calendar.startOfDay(for: sample.date)
            totals[day] = max(totals[day] ?? sample.value, sample.value)
        }
        if let live = todaySteps {
            let day = calendar.startOfDay(for: today)
            totals[day] = max(totals[day] ?? Double(live), Double(live))
        }
        return totals
    }

    private func dayTotal(_ day: Date) -> Double? {
        dailyTotals[calendar.startOfDay(for: day)]
    }

    private var activityLabels: [(String, Double)] {
        switch activityPeriod {
        case .day:
            return [("00:00", 0), ("06:00", 0.25), ("12:00", 0.5), ("18:00", 0.75)]
        case .week:
            return DashboardActivityLogic.weekDays(endingOn: activityEnd, calendar: calendar).enumerated().map { index, date in
                (MetricDetailFormat.weekday(date), (Double(index) + 0.5) / 7)
            }
        case .month:
            let days = DashboardActivityLogic.monthDays(containing: activityEnd, calendar: calendar)
            return [1, 7, 14, 21, 28].compactMap { day in
                guard day <= days.count else { return nil }
                return ("\(day)", (Double(day) - 0.5) / Double(days.count))
            }
        }
    }

    private var activityDateTitle: String {
        switch activityPeriod {
        case .day:
            return MetricDetailFormat.dayTitle(activityEnd, today: calendar.startOfDay(for: today), calendar: calendar)
        case .week:
            let days = DashboardActivityLogic.weekDays(endingOn: activityEnd, calendar: calendar)
            return MetricDetailFormat.rangeTitle(start: days.first ?? activityEnd, end: days.last ?? activityEnd)
        case .month:
            return MetricDetailFormat.monthTitle(activityEnd)
        }
    }

    private var pulsePeriod: PulsePeriod {
        switch activityPeriod {
        case .day: return .day
        case .week: return .week
        case .month: return .month
        }
    }

    private func dashboardPeriod(_ period: PulsePeriod) -> DashboardActivityPeriod {
        switch period {
        case .day: return .day
        case .week: return .week
        case .month: return .month
        }
    }

    private var periodTotalTitle: String {
        switch activityPeriod {
        case .day: return L10n.Home.totalDay
        case .week: return L10n.Home.totalWeek
        case .month: return L10n.Home.totalMonth
        }
    }

    private var periodTotalText: String {
        if let total = DashboardActivityLogic.periodTotal(activityBars) {
            return stepPhrase(Int(total.rounded()))
        }
        if activityPeriod == .day, let total = dayTotal(activityEnd) ?? (calendar.isDateInToday(activityEnd) ? todaySteps.map(Double.init) : nil) {
            return stepPhrase(Int(total.rounded()))
        }
        return "—"
    }

    private var dayFallback: some View {
        VStack(spacing: 8) {
            if let total = dayTotal(activityEnd) ?? (calendar.isDateInToday(activityEnd) ? todaySteps.map(Double.init) : nil) {
                Text(L10n.Home.hourlyUnavailable)
                    .font(.system(size: 14))
                    .foregroundStyle(MetricDetailStyle.secondaryText)
                if let goal = stepGoal, calendar.isDateInToday(activityEnd) {
                    Text(DashboardActivityLogic.goalPercent(steps: Int(total.rounded()), goal: goal) ?? "")
                        .font(.system(size: 15, weight: .semibold))
                        .foregroundStyle(MetricDetailStyle.primary(.steps))
                }
            } else {
                Text(L10n.Home.noActivityData)
                    .font(.system(size: 14))
                    .foregroundStyle(MetricDetailStyle.tertiaryText)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 72)
    }

    private func selectedNumber(_ bar: DashboardStepBar?) -> String {
        guard let steps = bar?.steps else {
            if activityPeriod == .day, let total = dayTotal(activityEnd) ?? todaySteps.map(Double.init) {
                return MetricDetailFormat.number(total, kind: .steps)
            }
            return "—"
        }
        return MetricDetailFormat.number(steps, kind: .steps)
    }

    private func stepWord(_ steps: Double?) -> String {
        DashboardActivityLogic.stepWord(
            count: Int((steps ?? 0).rounded()),
            language: LanguageStoreBootstrap.code,
            one: L10n.Home.stepOne,
            few: L10n.Home.stepFew,
            many: L10n.Home.stepMany
        )
    }

    private func selectedCaption(_ bar: DashboardStepBar?) -> String {
        if activityPeriod == .day, activityBars.count == 24, let bar, selectedBarID != nil {
            return "\(MetricDetailFormat.clock(bar.start))–\(MetricDetailFormat.clock(bar.end))"
        }
        if activityPeriod == .day {
            return L10n.Home.dayTotalCaption
        }
        guard let bar else { return L10n.Home.noData }
        if activityPeriod == .week {
            return weekdayDate(bar.start)
        }
        return MetricDetailFormat.historyDay(bar.start)
    }

    private func stepPhrase(_ count: Int) -> String {
        let word = DashboardActivityLogic.stepWord(
            count: count,
            language: LanguageStoreBootstrap.code,
            one: L10n.Home.stepOne,
            few: L10n.Home.stepFew,
            many: L10n.Home.stepMany
        )
        return "\(MetricDetailFormat.number(Double(count), kind: .steps)) \(word)"
    }

    private func pulseTime(_ date: Date?) -> String {
        guard let date else { return L10n.Home.noData }
        if calendar.isDateInToday(date) { return MetricDetailFormat.clock(date) }
        return "\(MetricDetailFormat.dayMonth(date)), \(MetricDetailFormat.clock(date))"
    }

    private func weekdayDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = MetricDetailFormat.locale
        formatter.setLocalizedDateFormatFromTemplate("EEEE, d MMMM")
        return formatter.string(from: date)
    }

    private func sleepCaption(_ sleep: BetaSleepSyncService.HomeSleepSummary) -> String {
        let start = BetaSleepSyncService.clockText(sleep.fallAsleep) ?? "—"
        let end = BetaSleepSyncService.clockText(sleep.wake) ?? "—"
        let wake = BetaSleepSyncService.parseSleepDate(sleep.wake) ?? sleep.date
        if calendar.isDateInToday(wake) { return "\(start) — \(end)" }
        return "\(MetricDetailFormat.dayMonth(wake)), \(start) — \(end)"
    }

    private var sleepSpans: [SleepSpan]? {
        guard let sleep = sleepSync.homeSleep else { return nil }
        let sessions = sleepStore.sessions(on: sleep.date)
        let spans = sessions.flatMap(\.spans)
        return spans.isEmpty ? nil : spans
    }

    private var watchTitle: String {
        let name = vm.currentDeviceName
        let device = (name.isEmpty || name == "-") ? L10n.Home.watchFallback : name
        return "\(device) · \(vm.bleService.linkStatusLabel)"
    }

    private var watchTint: Color {
        vm.bleService.isWatchSessionReady ? Color(red: 66 / 255, green: 219 / 255, blue: 121 / 255) : MetricDetailStyle.tertiaryText
    }

    private var syncText: String {
        if watchSync.isRunning { return L10n.Home.syncRunning }
        guard let at = watchSync.lastCompleteAt ?? vm.lastWatchSyncAt else { return L10n.Home.syncUnknown }
        if calendar.isDateInToday(at) {
            return String(format: L10n.Home.syncAt, MetricDetailFormat.clock(at))
        }
        return "\(MetricDetailFormat.dayMonth(at)), \(MetricDetailFormat.clock(at))"
    }

    private var batteryPercent: Int? {
        guard let info = vm.bleService.batteryInfo, info.isPercent else { return nil }
        return info.battery
    }

    private func batteryColor(_ value: Int) -> Color {
        if value <= 10 { return Color.red }
        if value <= 20 { return Color.yellow }
        return Color(red: 66 / 255, green: 219 / 255, blue: 121 / 255)
    }

    private func batteryIcon(_ value: Int) -> String {
        if value <= 10 { return "battery.0" }
        if value <= 40 { return "battery.25" }
        if value <= 70 { return "battery.50" }
        return "battery.100"
    }

    private func selectPulse(_ id: String) {
        guard pulseSelection != id else { return }
        pulseSelection = id
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    private func selectBar(_ id: String) {
        guard selectedBarID != id else { return }
        selectedBarID = id
        if lastHaptic != id {
            lastHaptic = id
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
        }
    }

    private func shiftActivity(_ direction: Int) {
        guard direction < 0 || DashboardActivityLogic.canMoveForward(end: activityEnd, today: today, calendar: calendar) else { return }
        activityEnd = DashboardActivityLogic.clampedEnd(
            DashboardActivityLogic.shift(activityEnd, period: activityPeriod, by: direction, calendar: calendar),
            today: today,
            calendar: calendar
        )
        selectedBarID = nil
        Task { await loadSteps() }
    }

    private func openSteps() {
        guard let router else { return }
        let service = router.metricService(.steps, in: tab) {
            VitalMetricService(kind: .steps, auth: auth, health: vm.healthService, ble: vm.bleService)
        }
        service.period = pulsePeriod
        service.rangeEnd = calendar.startOfDay(for: selectedBarDay)
        router.push(.metric(.steps), initialPeriod: pulsePeriod)
    }

    private var selectedBarDay: Date {
        activityBars.first { $0.id == selectedBarID }?.start ?? activityEnd
    }

    private func loadSteps() async {
        guard let uid = auth.session?.user.id else {
            stepSamples = []
            return
        }
        let window = stepWindow
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        struct Row: Decodable {
            let value: Double
            let recorded_at: String
        }
        do {
            let response: PostgrestResponse<[Row]> = try await auth.client
                .from("measurements")
                .select("value,recorded_at")
                .eq("user_id", value: uid.uuidString)
                .eq("metric", value: "steps")
                .gte("recorded_at", value: iso.string(from: window.start))
                .lt("recorded_at", value: iso.string(from: window.end))
                .order("recorded_at", ascending: true)
                .execute()
            let parsed = response.value.compactMap { row -> DashboardStepSample? in
                guard let date = Self.parse(row.recorded_at) else { return nil }
                return DashboardStepSample(date: date, value: row.value)
            }
            if !parsed.isEmpty || stepSamples.isEmpty { stepSamples = parsed }
            if selectedBarID == nil {
                selectedBarID = DashboardActivityLogic.defaultSelection(bars: activityBars, today: today, calendar: calendar)
            }
        } catch {
            if stepSamples.isEmpty { stepSamples = [] }
        }
    }

    private var stepWindow: (start: Date, end: Date) {
        switch activityPeriod {
        case .day:
            let start = calendar.startOfDay(for: activityEnd)
            return (start, calendar.date(byAdding: .day, value: 1, to: start) ?? start)
        case .week:
            let days = DashboardActivityLogic.weekDays(endingOn: activityEnd, calendar: calendar)
            let start = days.first ?? activityEnd
            let end = calendar.date(byAdding: .day, value: 1, to: days.last ?? activityEnd) ?? activityEnd
            return (start, end)
        case .month:
            let days = DashboardActivityLogic.monthDays(containing: activityEnd, calendar: calendar)
            let start = days.first ?? activityEnd
            let end = calendar.date(byAdding: .day, value: 1, to: days.last ?? activityEnd) ?? activityEnd
            return (start, end)
        }
    }

    private static func parse(_ raw: String) -> Date? {
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = fractional.date(from: raw) { return date }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        return plain.date(from: raw)
    }
}
#endif
