import SwiftUI

/// Product home — connected / disconnected watch hero + indicators (Figma).
struct DashboardPage: View {
    @EnvironmentObject private var vm: BluetoothViewModel
    @EnvironmentObject private var auth: AuthService
    @EnvironmentObject private var language: LanguageStore
    @Binding var selectedTab: MainTab

    @StateObject private var indicators: IndicatorsService
    #if TAMYRFLOW_BETA
    @ObservedObject private var metricSync = MetricHistorySyncService.shared
    @ObservedObject private var sleepSync = BetaSleepSyncService.shared
    @ObservedObject private var watchSync = WatchFullSyncService.shared
    #endif
    @State private var activityPeriod: HomeActivityPeriod = .week
    @State private var showConnectWatch = false
    @State private var showMyWatch = false
    @State private var showNotifications = false

    init(selectedTab: Binding<MainTab>, auth: AuthService) {
        _selectedTab = selectedTab
        _indicators = StateObject(wrappedValue: IndicatorsService(auth: auth))
    }

    private var isWatchConnected: Bool {
        vm.bleService.isWatchSessionReady
    }

    #if TAMYRFLOW_BETA
    @Environment(\.appRouter) private var router

    var body: some View {
        let _ = language.revision
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 16) {
                header
                watchCard
                indicatorsSection
                routeLink(.hrv) { HRVHomeCard() }
                    .buttonStyle(.plain)
                sleepHomeCard
                activitySection
            }
            .padding(.horizontal, ProfileTheme.contentInset)
            .padding(.top, 8)
            .padding(.bottom, 20)
        }
        .background {
            HomeBackgroundView()
        }
        .task {
            metricSync.loadCache()
            HRVHistoryStore.shared.reload()
            sleepSync.loadLatestStoredSleepForHome()
            await indicators.refreshIfStale()
        }
        .onChange(of: watchSync.finishedAt) { _, _ in
            Task { await indicators.refresh() }
        }
        .onReturnToRoot(.home) {
            sleepSync.loadLatestStoredSleepForHome()
            Task { await indicators.refreshIfStale() }
        }
        .refreshOnReturn {
            Task { await indicators.refreshIfDayChanged() }
        }
        .refreshable {
            vm.healthService.dismissMeasurementOverlay()
            await vm.performPullToRefresh(auth: auth)
            await indicators.refresh()
        }
    }

    private func routeLink<Label: View>(_ route: AppRoute, @ViewBuilder label: () -> Label) -> some View {
        Button { router?.push(route) } label: { label() }
    }
    #else
    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    header
                    watchCard
                    indicatorsSection
                    activitySection
                }
                .padding(.horizontal, ProfileTheme.contentInset)
                .padding(.top, 8)
                .padding(.bottom, 28)
            }
            // Background fills under the status bar; ScrollView content keeps safe area
            // (a sibling ZStack + ignoresSafeArea previously shoved the logo/watch off-screen).
            .background {
                HomeBackgroundView()
            }
            .toolbar(.hidden, for: .navigationBar)
            .toolbarBackground(.hidden, for: .navigationBar)
            .task {
                await vm.performPullToRefresh(auth: auth)
                await indicators.refresh()
            }
            .onAppear {
                Task { await indicators.refresh() }
            }
            .refreshable {
                // Never leave a stuck measuring HUD after Home pull.
                vm.healthService.dismissMeasurementOverlay()
                await vm.performPullToRefresh(auth: auth)
                await indicators.refresh()
            }
            .id(language.code)
            .navigationDestination(isPresented: $showMyWatch) {
                MyWatchPage()
            }
            .navigationDestination(isPresented: $showNotifications) {
                NotificationsPage()
            }
            .fullScreenCover(isPresented: $showConnectWatch) {
                WatchConnectFlowView {
                    showConnectWatch = false
                }
            }
        }
    }
    #endif

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    BrandLogoMark()
                    Text("TAMYR FLOW")
                        .font(AppFont.interBold(18))
                        .tracking(1.1)
                        .foregroundStyle(.white)
                }
                Text(L10n.Home.tagline)
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.muted)
            }
            Spacer()
            NotificationsBellButton {
#if TAMYRFLOW_BETA
router?.push(.notifications)
#else
showNotifications = true
#endif
}
        }
    }

    // MARK: - Watch card

    @ViewBuilder
    private var watchCard: some View {
        if isWatchConnected {
            Button {
#if TAMYRFLOW_BETA
router?.push(.myWatch)
#else
showMyWatch = true
#endif
} label: {
                connectedWatchCard
            }
            .buttonStyle(.plain)
        } else {
            disconnectedWatchCard
        }
    }

    private var connectedWatchCard: some View {
        HStack(spacing: 14) {
            Image("HomeWatchConnected")
                .resizable()
                .scaledToFit()
                .frame(width: 88, height: 88)

            VStack(alignment: .leading, spacing: 7) {
                HStack(spacing: 6) {
                    Circle().fill(ProfileTheme.connected).frame(width: 7, height: 7)
                    Text(L10n.Home.watchConnected)
                        .font(AppFont.interBold(15))
                        .foregroundStyle(.white)
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ProfileTheme.muted)
                }
                Text(watchDisplayName)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(ProfileTheme.muted)
                    .lineLimit(1)

                Label(vm.batteryText, systemImage: "battery.100")
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.connected)

                // Own row so “Sync: Today, 18:23” is never clipped by battery/chevron.
                #if TAMYRFLOW_BETA
                WatchSyncStatusView(font: AppFont.interBold(11), color: ProfileTheme.accentSoft)
                #else
                Label(syncLabel, systemImage: "arrow.triangle.2.circlepath")
                    .font(AppFont.interBold(11))
                    .foregroundStyle(ProfileTheme.accentSoft)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                #endif
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(14)
        .homeGlassCard()
    }

    private var disconnectedWatchCard: some View {
        HStack(alignment: .center, spacing: 14) {
            Image("HomeWatchDisconnected")
                .resizable()
                .scaledToFit()
                .frame(width: 86, height: 110)

            VStack(alignment: .leading, spacing: 10) {
                Text(L10n.Home.watchDisconnected)
                    .font(AppFont.interBold(16))
                    .foregroundStyle(.white)
                Text(watchDisconnectedBody)
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                #if TAMYRFLOW_BETA
                if watchSync.lastCompleteAt != nil {
                    WatchSyncStatusView(font: AppFont.interBold(11), color: ProfileTheme.accentSoft)
                }
                #endif

                HStack(spacing: 8) {
                    Button {
#if TAMYRFLOW_BETA
router?.present(.connectWatch)
#else
showConnectWatch = true
#endif
} label: {
                        Text(L10n.Home.connectWatch)
                            .font(AppFont.interBold(13))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(
                                Capsule().fill(ProfileTheme.accent)
                                    .shadow(color: ProfileTheme.accent.opacity(0.45), radius: 8, y: 2)
                            )
                    }
                    .buttonStyle(.plain)

                    Button {
#if TAMYRFLOW_BETA
router?.push(.myWatch)
#else
showMyWatch = true
#endif
} label: {
                        Text(L10n.Home.moreDetails)
                            .font(AppFont.interBold(13))
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 10)
                            .background(
                                Capsule()
                                    .strokeBorder(ProfileTheme.cardBorder, lineWidth: 1)
                                    .background(Capsule().fill(Color.white.opacity(0.04)))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(14)
        .homeGlassCard()
    }

    // MARK: - Indicators

    private var indicatorsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.Home.mainIndicators)
                    .font(AppFont.interBold(17))
                    .foregroundStyle(.white)
                Spacer()
                Button { selectedTab = .metrics } label: {
                    Text(L10n.Home.allData)
                        .font(AppFont.interBold(13))
                        .foregroundStyle(ProfileTheme.accent)
                        #if TAMYRFLOW_BETA
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                        #endif
                }
                .buttonStyle(.plain)
            }

            #if TAMYRFLOW_BETA
            routeLink(.pulse) {
                pulseCard
            }
            .buttonStyle(.plain)
            #else
            NavigationLink {
                PulsePageView(auth: auth, health: vm.healthService, ble: vm.bleService)
            } label: {
                pulseCard
            }
            .buttonStyle(.plain)
            #endif

            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                #if TAMYRFLOW_BETA
                routeLink(.metric(.spo2)) {
                    smallMetricCard(
                        title: L10n.Home.oxygen,
                        value: oxygenText,
                        subtitle: statSubtitle(for: .spo2, unit: ""),
                        tint: Color(red: 0.25, green: 0.65, blue: 1.0),
                        icon: "drop.fill"
                    )
                }
                .buttonStyle(.plain)
                #else
                NavigationLink {
                    VitalMetricPageView(
                        kind: .spo2,
                        auth: auth,
                        health: vm.healthService,
                        ble: vm.bleService
                    )
                } label: {
                    smallMetricCard(
                        title: L10n.Home.oxygen,
                        value: oxygenText,
                        subtitle: statSubtitle(for: .spo2, unit: ""),
                        tint: Color(red: 0.25, green: 0.65, blue: 1.0),
                        icon: "drop.fill"
                    )
                }
                .buttonStyle(.plain)
                #endif

                #if TAMYRFLOW_BETA
                routeLink(.metric(.temperature)) {
                    smallMetricCard(
                        title: L10n.Home.temperature,
                        value: temperatureText,
                        subtitle: statSubtitle(for: .temperature, unit: temperatureUnit),
                        tint: Color(red: 1.0, green: 0.55, blue: 0.2),
                        icon: "thermometer.medium"
                    )
                }
                .buttonStyle(.plain)
                #else
                NavigationLink {
                    VitalMetricPageView(
                        kind: .temperature,
                        auth: auth,
                        health: vm.healthService,
                        ble: vm.bleService
                    )
                } label: {
                    smallMetricCard(
                        title: L10n.Home.temperature,
                        value: temperatureText,
                        subtitle: statSubtitle(for: .temperature, unit: temperatureUnit),
                        tint: Color(red: 1.0, green: 0.55, blue: 0.2),
                        icon: "thermometer.medium"
                    )
                }
                .buttonStyle(.plain)
                #endif

                #if TAMYRFLOW_BETA
                routeLink(.metric(.bloodPressure)) {
                    smallMetricCard(
                        title: L10n.Home.pressure,
                        value: pressureText,
                        subtitle: statSubtitle(for: .bloodPressure, unit: L10n.Indicators.unit(for: .bloodPressure)),
                        tint: Color(red: 0.7, green: 0.4, blue: 1.0),
                        icon: "waveform.path.ecg"
                    )
                }
                .buttonStyle(.plain)
                #else
                NavigationLink {
                    VitalMetricPageView(
                        kind: .bloodPressure,
                        auth: auth,
                        health: vm.healthService,
                        ble: vm.bleService
                    )
                } label: {
                    smallMetricCard(
                        title: L10n.Home.pressure,
                        value: pressureText,
                        subtitle: statSubtitle(for: .bloodPressure, unit: L10n.Indicators.unit(for: .bloodPressure)),
                        tint: Color(red: 0.7, green: 0.4, blue: 1.0),
                        icon: "waveform.path.ecg"
                    )
                }
                .buttonStyle(.plain)
                #endif

                #if TAMYRFLOW_BETA
                routeLink(.metric(.steps)) {
                    stepsCard
                }
                .buttonStyle(.plain)
                #else
                NavigationLink {
                    VitalMetricPageView(
                        kind: .steps,
                        auth: auth,
                        health: vm.healthService,
                        ble: vm.bleService
                    )
                } label: {
                    stepsCard
                }
                .buttonStyle(.plain)
                #endif
            }
        }
    }

    private var pulseCard: some View {
        HStack(spacing: 14) {
            ZStack {
                Circle()
                    .fill(Color.red.opacity(0.22))
                    .frame(width: 54, height: 54)
                    .shadow(color: Color.red.opacity(0.45), radius: 10, y: 0)
                Image(systemName: "heart.fill")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(Color.red)
            }

            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.Home.pulse)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(ProfileTheme.muted)
                Text(pulseText)
                    .font(AppFont.interBold(28))
                    .foregroundStyle(.white)
                Text(pulseStatLine)
                    .font(AppFont.interBold(11))
                    .foregroundStyle(ProfileTheme.muted)
            }

            Spacer(minLength: 8)

            if let trend = card(for: .heartRate)?.trendPercent {
                trendChip(trend)
            }
        }
        .padding(16)
        .homeGlassCard()
    }

    private func smallMetricCard(
        title: String,
        value: String,
        subtitle: String,
        tint: Color,
        icon: String
    ) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(tint)
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(tint.opacity(0.18)))
                Spacer()
            }
            Text(title)
                .font(AppFont.interBold(12))
                .foregroundStyle(ProfileTheme.muted)
            Text(value)
                .font(AppFont.interBold(20))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
            Text(subtitle)
                .font(AppFont.interBold(11))
                .foregroundStyle(ProfileTheme.muted)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .homeGlassCard()
    }

    private func trendChip(_ trend: Double) -> some View {
        let up = trend >= 0
        return HStack(spacing: 4) {
            Image(systemName: up ? "arrow.up.right" : "arrow.down.right")
                .font(.system(size: 10, weight: .bold))
            Text(String(format: "%+.0f%%", trend))
                .font(AppFont.interBold(11))
        }
        .foregroundStyle(up ? ProfileTheme.connected : Color.orange)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            Capsule()
                .fill((up ? ProfileTheme.connected : Color.orange).opacity(0.16))
        )
    }

    /// Beta shows °C next to the value, so the line below holds only the time.
    private var temperatureUnit: String {
        #if TAMYRFLOW_BETA
        ""
        #else
        "°C"
        #endif
    }

    private var knownSteps: Int? {
        #if TAMYRFLOW_BETA
        vm.healthService.todaySteps ?? metricSync.todayActivity?.steps
        #else
        vm.healthService.todaySteps
        #endif
    }

    private var stepsCard: some View {
        let steps = knownSteps
        let target = 10_000
        let ratio = steps.map { min(1, Double($0) / Double(target)) } ?? 0

        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "figure.walk")
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(Color(red: 0.2, green: 0.85, blue: 0.65))
                    .frame(width: 28, height: 28)
                    .background(Circle().fill(Color(red: 0.2, green: 0.85, blue: 0.65).opacity(0.18)))
                Spacer()
                ZStack {
                    Circle()
                        .stroke(Color.white.opacity(0.1), lineWidth: 4)
                    Circle()
                        .trim(from: 0, to: ratio)
                        .stroke(Color(red: 0.2, green: 0.85, blue: 0.65), style: StrokeStyle(lineWidth: 4, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                    Text(steps == nil ? "—" : "\(Int(ratio * 100))%")
                        .font(AppFont.interBold(9))
                        .foregroundStyle(.white)
                }
                .frame(width: 36, height: 36)
            }
            Text(L10n.Home.steps)
                .font(AppFont.interBold(12))
                .foregroundStyle(ProfileTheme.muted)
            if let steps {
                Text("\(formatInt(steps))")
                    .font(AppFont.interBold(20))
                    .foregroundStyle(.white)
                Text(String(format: L10n.Home.stepsOf, formatInt(target)))
                    .font(AppFont.interBold(11))
                    .foregroundStyle(ProfileTheme.muted)
            } else {
                Text(L10n.Home.noData)
                    .font(AppFont.interBold(20))
                    .foregroundStyle(.white)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .homeGlassCard()
    }

    // MARK: - Activity

    private var activitySection: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(L10n.Home.activity)
                    .font(AppFont.interBold(17))
                    .foregroundStyle(.white)
                Spacer()
                activityPeriodPills
            }

            VStack(alignment: .leading, spacing: 10) {
                Text(activitySummaryText)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(ProfileTheme.muted)

                ZStack {
                    Group {
                        switch activityPeriod {
                        case .day:
                            homeDayActivityView
                        case .week:
                            HomeActivityBars(
                                values: weekBarValues,
                                labels: weekBarLabels,
                                highlightIndex: weekHighlightIndex,
                                labelEvery: 1
                            )
                        case .month:
                            HomeActivityBars(
                                values: monthBarValues,
                                labels: monthBarLabels,
                                highlightIndex: monthHighlightIndex,
                                labelEvery: 5
                            )
                        }
                    }
                    .frame(height: 160)
                    .padding(.top, 4)

                    if activityValuesForPeriod.allSatisfy({ $0 <= 0 }) {
                        activityEmptyOverlay
                    }
                }
            }
            .padding(14)
            .homeGlassCard()
        }
        .onChange(of: activityPeriod) { _, period in
            Task { await loadActivityPeriod(period) }
        }
    }

    private var activityPeriodPills: some View {
        HStack(spacing: 4) {
            ForEach(HomeActivityPeriod.allCases) { period in
                Button {
                    activityPeriod = period
                } label: {
                    Text(period.title)
                        .font(AppFont.interBold(11))
                        .foregroundStyle(activityPeriod == period ? .white : ProfileTheme.muted)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 7)
                        .background(
                            Capsule()
                                .fill(activityPeriod == period ? ProfileTheme.accent : Color.clear)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.06)))
    }

    private var activityEmptyOverlay: some View {
        VStack(spacing: 10) {
            Image(systemName: "applewatch")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(ProfileTheme.accent)
            Text(L10n.Home.noActivityData)
                .font(AppFont.interBold(13))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 16)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(Color.black.opacity(0.55))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(ProfileTheme.cardBorder.opacity(0.6), lineWidth: 1)
                )
        )
    }

    /// Day = today progress (not a fake week chart).
    private var homeDayActivityView: some View {
        let steps = todayStepsValue
        let target = max(Int(vm.targetSteps) ?? 8_000, 1)
        let ratio = min(1, Double(steps) / Double(target))

        return VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(formatInt(steps))
                    .font(AppFont.interBold(36))
                    .foregroundStyle(.white)
                Text(String(format: L10n.Home.stepsOf, formatInt(target)))
                    .font(AppFont.interBold(14))
                    .foregroundStyle(ProfileTheme.muted)
                Spacer()
                Text("\(Int((ratio * 100).rounded()))%")
                    .font(AppFont.interBold(15))
                    .foregroundStyle(ProfileTheme.accent)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.1))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [ProfileTheme.accent, Color.cyan.opacity(0.75)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(10, geo.size.width * CGFloat(ratio)))
                        .shadow(color: ProfileTheme.accent.opacity(0.45), radius: 8, y: 0)
                }
            }
            .frame(height: 14)

            Text(L10n.Home.syncToday)
                .font(AppFont.interBold(12))
                .foregroundStyle(ProfileTheme.muted)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.top, 8)
    }

    private func loadActivityPeriod(_ period: HomeActivityPeriod) async {
        switch period {
        case .day, .week:
            if indicators.period != .days7 {
                await indicators.setPeriod(.days7)
            }
        case .month:
            if indicators.period != .days30 {
                await indicators.setPeriod(.days30)
            }
        }
    }

    // MARK: - Data helpers

    private var watchDisconnectedBody: String {
        #if TAMYRFLOW_BETA
        if vm.bleService.hasSavedPairing {
            return vm.bleService.linkStatusLabel
        }
        #endif
        return L10n.Home.watchDisconnectedBody
    }

    private var watchDisplayName: String {
        let name = vm.currentDeviceName.trimmingCharacters(in: .whitespacesAndNewlines)
        if name.isEmpty || name == "-" { return "Tamyr Watch" }
        return name
    }

    private var syncLabel: String {
        if let at = vm.healthService.lastDailySyncAt {
            if Calendar.current.isDateInToday(at) {
                return "\(L10n.Home.syncPrefix): \(L10n.Home.syncToday), \(Self.shortTime.string(from: at))"
            }
            return "\(L10n.Home.syncPrefix): \(Self.shortTime.string(from: at))"
        }
        return "\(L10n.Home.syncPrefix): —"
    }

    private func card(for kind: IndicatorKind) -> IndicatorCardModel? {
        indicators.cards.first(where: { $0.kind == kind })
    }

    #if TAMYRFLOW_BETA
    /// The newest record by measurement time, whether it came from the watch or from the account.
    private func newestSample(_ kind: IndicatorKind) -> (value: Double, secondary: Double?, recordedAt: Date)? {
        let local = metricSync.latest[kind.metricKey]
        if let card = card(for: kind), let value = card.lastValue, let date = card.lastRecordedAt,
           date > (local?.recordedAt ?? .distantPast) {
            return (value, card.lastSecondary, date)
        }
        return local.map { ($0.value, $0.secondary, $0.recordedAt) }
    }
    #endif

    private var pulseValue: Int? {
        #if TAMYRFLOW_BETA
        if let sample = newestSample(.heartRate), (30...250).contains(sample.value) {
            return Int(sample.value.rounded())
        }
        #endif
        if let hr = vm.healthService.heartRate?.value, (30...250).contains(hr) { return hr }
        if let last = vm.healthService.heartRateHistory.last?.value, last >= 30 {
            return Int(last.rounded())
        }
        if let stored = card(for: .heartRate)?.primaryValue, stored >= 30 {
            return Int(stored.rounded())
        }
        return nil
    }

    private var pulseText: String {
        if let v = pulseValue { return "\(v)" }
        return L10n.Home.noData
    }

    private var pulseStatLine: String {
        if pulseValue != nil {
            #if TAMYRFLOW_BETA
            if let sample = newestSample(.heartRate) {
                return "\(L10n.Home.bpm) · \(PulseFormatters.relativeDateTime(sample.recordedAt))"
            }
            #endif
            if let trend = card(for: .heartRate)?.trendPercent {
                return "\(L10n.Home.bpm) · \(String(format: "%+.0f%%", trend))"
            }
            return L10n.Home.bpm
        }
        return L10n.Home.statsFromHistory
    }

    private var oxygenText: String {
        #if TAMYRFLOW_BETA
        if let sample = newestSample(.spo2), sample.value > 0 {
            return "\(Int(sample.value.rounded()))%"
        }
        #endif
        if let v = vm.healthService.oxygen?.value, v > 0 { return "\(v)%" }
        if let stored = card(for: .spo2)?.primaryValue, stored > 0 {
            return "\(Int(stored.rounded()))%"
        }
        return L10n.Home.noData
    }

    private var pressureText: String {
        #if TAMYRFLOW_BETA
        if let sample = newestSample(.bloodPressure),
           sample.value > 0, let dia = sample.secondary, dia > 0 {
            return "\(Int(sample.value.rounded()))/\(Int(dia.rounded()))"
        }
        #endif
        if let bp = vm.healthService.bloodPressure,
           bp.systolic > 0, bp.diastolic > 0 {
            return "\(bp.systolic)/\(bp.diastolic)"
        }
        if let card = card(for: .bloodPressure), let sys = card.primaryValue, sys > 0 {
            if let dia = card.secondaryValue, dia > 0 {
                return "\(Int(sys.rounded()))/\(Int(dia.rounded()))"
            }
            return "\(Int(sys.rounded()))"
        }
        return L10n.Home.noData
    }

    private var temperatureText: String {
        #if TAMYRFLOW_BETA
        if let sample = newestSample(.temperature), sample.value > 30 {
            return String(format: "%.1f °C", sample.value)
        }
        #endif
        if let body = vm.healthService.temperature?.bodyTemperature, body > 30 {
            return String(format: "%.1f °C", body)
        }
        if let last = vm.healthService.bodyTemperatureHistory.last?.value, last > 30 {
            return String(format: "%.1f °C", last)
        }
        if let stored = card(for: .temperature)?.primaryValue, stored > 30 {
            return String(format: "%.1f °C", stored)
        }
        return L10n.Home.noData
    }

    private func statSubtitle(for kind: IndicatorKind, unit: String) -> String {
        #if TAMYRFLOW_BETA
        if let sample = newestSample(kind) {
            let time = PulseFormatters.relativeDateTime(sample.recordedAt)
            return unit.isEmpty ? time : "\(unit) · \(time)"
        }
        if displayedValueExists(for: kind) {
            return unit.isEmpty ? L10n.Pulse.lastMeasurement : unit
        }
        return L10n.Home.statsFromHistory
        #else
        guard let card = card(for: kind), card.primaryValue != nil else {
            return L10n.Home.statsFromHistory
        }
        if let trend = card.trendPercent {
            return "\(unit) · \(String(format: "%+.0f%%", trend))"
        }
        return unit
        #endif
    }

    private func displayedValueExists(for kind: IndicatorKind) -> Bool {
        switch kind {
        case .spo2:
            return oxygenText != L10n.Home.noData
        case .temperature:
            return temperatureText != L10n.Home.noData
        case .bloodPressure:
            return pressureText != L10n.Home.noData
        default:
            return card(for: kind)?.primaryValue != nil
        }
    }

    #if TAMYRFLOW_BETA
    private var sleepHomeCard: some View {
        Button {
            router?.push(.sleep)
        } label: {
            HStack(spacing: 14) {
                Image(systemName: "moon.fill")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(Color(red: 0.62, green: 0.72, blue: 1.0))
                    .frame(width: 48, height: 48)
                    .background(Circle().fill(Color(red: 0.35, green: 0.45, blue: 0.95).opacity(0.22)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Home.sleep)
                        .font(AppFont.interBold(13))
                        .foregroundStyle(ProfileTheme.muted)
                    if let sleep = sleepSync.homeSleep {
                        Text(String(format: L10n.Home.sleepDurationFormat, sleep.minutes / 60, sleep.minutes % 60))
                            .font(AppFont.interBold(22))
                            .foregroundStyle(.white)
                        Text(sleepRangeText(sleep))
                            .font(AppFont.interBold(12))
                            .foregroundStyle(ProfileTheme.muted)
                        Text(sleepDayText(sleep))
                            .font(AppFont.interBold(12))
                            .foregroundStyle(ProfileTheme.muted)
                    } else {
                        Text(L10n.Home.noData)
                            .font(AppFont.interBold(22))
                            .foregroundStyle(.white)
                        Text(L10n.Home.sleepSyncWatch)
                            .font(AppFont.interBold(12))
                            .foregroundStyle(ProfileTheme.muted)
                    }
                }
                Spacer()
            }
            .padding(16)
            .homeGlassCard()
        }
        .buttonStyle(.plain)
    }

    private func sleepRangeText(_ sleep: BetaSleepSyncService.HomeSleepSummary) -> String {
        let start = BetaSleepSyncService.clockText(sleep.fallAsleep) ?? "—"
        let end = BetaSleepSyncService.clockText(sleep.wake) ?? "—"
        return "\(start) — \(end)"
    }

    private func sleepDayText(_ sleep: BetaSleepSyncService.HomeSleepSummary) -> String {
        let wake = BetaSleepSyncService.parseSleepDate(sleep.wake) ?? sleep.date
        if Calendar.current.isDateInToday(wake) { return L10n.Home.sleepToday }
        if Calendar.current.isDateInYesterday(wake) { return L10n.Pulse.yesterday }
        let formatter = DateFormatter()
        formatter.locale = PulseFormatters.locale
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        return formatter.string(from: wake)
    }
    #endif

    private var todayStepsValue: Int {
        if let live = knownSteps, live > 0 { return live }
        if let series = card(for: .steps)?.series,
           let today = series.last(where: { Calendar.current.isDateInToday($0.date) }),
           today.value > 0 {
            return Int(today.value.rounded())
        }
        if let primary = card(for: .steps)?.primaryValue, primary > 0 {
            return Int(primary.rounded())
        }
        return 0
    }

    private var stepsSeries: [IndicatorDayPoint] {
        card(for: .steps)?.series ?? []
    }

    private var weekBarValues: [Double] {
        // Prefer last 7 days from Supabase; fall back to today's realtime band steps.
        if stepsSeries.count >= 7 {
            return Array(stepsSeries.suffix(7)).map(\.value)
        }
        var vals = Array(repeating: 0.0, count: 7)
        if todayStepsValue > 0 {
            let idx = (Calendar.current.component(.weekday, from: Date()) + 5) % 7 // Mon=0
            vals[idx] = Double(todayStepsValue)
        }
        return vals
    }

    private var weekBarLabels: [String] {
        [
            L10n.Home.weekdayMon, L10n.Home.weekdayTue, L10n.Home.weekdayWed,
            L10n.Home.weekdayThu, L10n.Home.weekdayFri, L10n.Home.weekdaySat, L10n.Home.weekdaySun
        ]
    }

    private var weekHighlightIndex: Int? {
        let idx = (Calendar.current.component(.weekday, from: Date()) + 5) % 7
        guard weekBarValues.indices.contains(idx), weekBarValues[idx] > 0 else { return nil }
        return idx
    }

    private var monthSeries: [IndicatorDayPoint] {
        let series = stepsSeries
        if series.count >= 28 {
            return Array(series.suffix(30))
        }
        // Pad to calendar days in current month window from available series / today.
        let cal = Calendar.current
        let end = cal.startOfDay(for: Date())
        let start = cal.date(byAdding: .day, value: -29, to: end) ?? end
        var byKey = Dictionary(uniqueKeysWithValues: series.map { ($0.dayKey, $0.value) })
        if todayStepsValue > 0 {
            byKey[GoalPeriodMath.dateOnlyString(end)] = Double(todayStepsValue)
        }
        var points: [IndicatorDayPoint] = []
        var day = start
        while day <= end {
            let key = GoalPeriodMath.dateOnlyString(day)
            points.append(
                IndicatorDayPoint(dayKey: key, date: day, value: byKey[key] ?? 0, valueSecondary: nil)
            )
            day = cal.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        }
        return points
    }

    private var monthBarValues: [Double] {
        monthSeries.map(\.value)
    }

    private var monthBarLabels: [String] {
        let cal = Calendar.current
        return monthSeries.map { "\(cal.component(.day, from: $0.date))" }
    }

    private var monthHighlightIndex: Int? {
        guard let idx = monthSeries.lastIndex(where: { Calendar.current.isDateInToday($0.date) }) else {
            return nil
        }
        return monthBarValues[idx] > 0 ? idx : nil
    }

    private var activityValuesForPeriod: [Double] {
        switch activityPeriod {
        case .day: return [Double(todayStepsValue)]
        case .week: return weekBarValues
        case .month: return monthBarValues
        }
    }

    private var activitySummaryText: String {
        switch activityPeriod {
        case .day:
            return String(format: L10n.Home.activityTotalFormat, formatInt(todayStepsValue))
        case .week:
            let total = Int(weekBarValues.reduce(0, +).rounded())
            return String(format: L10n.Home.activityWeekTotalFormat, formatInt(total))
        case .month:
            let vals = monthBarValues.filter { $0 > 0 }
            let total = Int(monthBarValues.reduce(0, +).rounded())
            if vals.isEmpty {
                return String(format: L10n.Home.activityMonthTotalFormat, formatInt(0))
            }
            let avg = Int((vals.reduce(0, +) / Double(vals.count)).rounded())
            return String(
                format: L10n.Home.activityMonthSummaryFormat,
                formatInt(total),
                formatInt(avg)
            )
        }
    }

    private func formatInt(_ n: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = " "
        return f.string(from: NSNumber(value: n)) ?? "\(n)"
    }

    private static let shortTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "HH:mm"
        return f
    }()
}

// MARK: - Models / helpers

enum HomeActivityPeriod: String, CaseIterable, Identifiable {
    case day, week, month
    var id: String { rawValue }
    var title: String {
        switch self {
        case .day: return L10n.Home.periodDay
        case .week: return L10n.Home.periodWeek
        case .month: return L10n.Home.periodMonth
        }
    }
}

private struct HomeActivityBars: View {
    let values: [Double]
    let labels: [String]
    let highlightIndex: Int?
    /// Show every N-th label (1 = all). Used for dense month charts.
    var labelEvery: Int = 1

    var body: some View {
        GeometryReader { geo in
            let count = max(values.count, 1)
            let spacing: CGFloat = count > 14 ? 2 : 8
            let maxV = max(values.max() ?? 1, 1)
            let totalSpacing = spacing * CGFloat(max(count - 1, 0))
            let barW = max(3, (geo.size.width - totalSpacing) / CGFloat(count))
            HStack(alignment: .bottom, spacing: spacing) {
                ForEach(0..<count, id: \.self) { i in
                    let value = values.indices.contains(i) ? values[i] : 0
                    let h = max(count > 14 ? 4 : 8, CGFloat(value / maxV) * (geo.size.height - 22))
                    let on = highlightIndex == i
                    let showLabel = i % max(labelEvery, 1) == 0 || i == count - 1
                    VStack(spacing: 6) {
                        RoundedRectangle(cornerRadius: count > 14 ? 3 : 6, style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: on
                                        ? [ProfileTheme.accent, Color.cyan.opacity(0.7)]
                                        : [ProfileTheme.accent.opacity(0.55), ProfileTheme.accent.opacity(0.2)],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                            .frame(width: barW, height: h)
                            .shadow(color: on ? ProfileTheme.accent.opacity(0.55) : .clear, radius: 8, y: 0)
                        Text(showLabel && labels.indices.contains(i) ? labels[i] : " ")
                            .font(AppFont.interBold(count > 14 ? 8 : 10))
                            .foregroundStyle(on ? .white : ProfileTheme.muted)
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottom)
                }
            }
        }
    }
}

private extension View {
    func homeGlassCard() -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(red: 6 / 255, green: 18 / 255, blue: 40 / 255).opacity(0.78))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [
                                        ProfileTheme.cardBorder.opacity(0.95),
                                        ProfileTheme.cardBorder.opacity(0.35)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                    )
            )
    }
}
