import SwiftUI

/// Metrics tab: period filters + indicator cards with sparklines.
struct IndicatorsPageView: View {
    @EnvironmentObject private var language: LanguageStore
    @EnvironmentObject private var vm: BluetoothViewModel
    private let auth: AuthService
    /// Tab stays mounted; refresh whenever this tab is shown so new Pulse rows appear.
    var isActive: Bool = true
    @StateObject private var service: IndicatorsService
    @State private var showCalendar = false
    @State private var calendarDate = Date()
    @State private var detailKind: IndicatorKind?
    #if TAMYRFLOW_BETA
    @ObservedObject private var sleepSync = BetaSleepSyncService.shared
    @ObservedObject private var watchSync = WatchFullSyncService.shared
    #endif
    @State private var errorAlert: String?
    @State private var showNotifications = false

    init(auth: AuthService, isActive: Bool = true) {
        self.auth = auth
        self.isActive = isActive
        _service = StateObject(wrappedValue: IndicatorsService(auth: auth))
    }

    #if TAMYRFLOW_BETA
    @Environment(\.appRouter) private var router

    var body: some View {
        let _ = language.revision
        ZStack {
            GoalsBackgroundView()

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 18) {
                    header
                    periodPills
                    dateRangeButton
                    if let error = service.lastError {
                        InlineErrorBanner(message: error, retry: { Task { await service.refresh() } }, close: { service.lastError = nil })
                    }
                    LazyVStack(spacing: 12) {
                        ForEach(service.cards) { card in
                            Button {
                                router?.push(.indicator(card.kind), initialPeriod: service.period == .days7 ? .week : .month)
                            } label: {
                                IndicatorCardView(card: card)
                            }
                            .buttonStyle(.plain)
                        }
                        Button {
                            router?.push(.hrv, initialPeriod: service.period == .days7 ? .week : .month)
                        } label: {
                            HRVIndicatorCard(days: service.period.dayCount, rangeEnd: service.rangeEnd)
                        }
                        .buttonStyle(.plain)
                        Button {
                            router?.push(.sleep)
                        } label: {
                            sleepCard
                        }
                        .buttonStyle(.plain)
                    }
                    .padding(.top, 2)
                }
                .padding(.horizontal, ProfileTheme.contentInset)
                .padding(.top, 6)
                .padding(.bottom, 20)
            }
            .refreshable {
                Task { await watchSync.sync(.pull) }
                await service.refresh()
            }
        }
        .task {
            sleepSync.loadLatestStoredSleepForHome()
            HRVHistoryStore.shared.reload()
            await service.refreshIfStale()
        }
        .onChange(of: watchSync.finishedAt) { _, _ in
            Task { await service.refresh() }
        }
        .onChange(of: isActive) { _, active in
            guard active else { return }
            Task { await service.refreshIfStale() }
        }
        .onReturnToRoot(.metrics) {
            Task { await service.refreshIfStale() }
        }
        .refreshOnReturn {
            Task { await service.refreshIfDayChanged() }
        }
        .sheet(isPresented: $showCalendar) {
            NavigationStack {
                DatePicker(
                    "",
                    selection: $calendarDate,
                    in: ...Date(),
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .tint(ProfileTheme.accent)
                .padding()
                .navigationTitle(L10n.Indicators.pickDate)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.Goals.done) {
                            showCalendar = false
                            Task { await service.setRangeEnd(calendarDate) }
                        }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .preferredColorScheme(.dark)
        }
    }
    #else
    var body: some View {
        NavigationStack {
            ZStack {
                GoalsBackgroundView()

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 18) {
                        header
                        periodPills
                        dateRangeButton

                        LazyVStack(spacing: 12) {
                            ForEach(service.cards) { card in
                                Button {
                                    detailKind = card.kind
                                } label: {
                                    IndicatorCardView(card: card)
                                }
                                .buttonStyle(.plain)
                            }

                        }
                        .padding(.top, 2)
                    }
                    .padding(.horizontal, ProfileTheme.contentInset)
                    .padding(.top, 6)
                    .padding(.bottom, 32)
                }
            }
            .navigationBarHidden(true)
            .navigationDestination(item: $detailKind) { kind in
                detailDestination(for: kind)
            }
            .navigationDestination(isPresented: $showNotifications) {
                NotificationsPage()
            }
        }
        .id(language.code)
        .task {
            await service.refresh()
        }
        .onChange(of: isActive) { _, active in
            guard active else { return }
            Task { await service.refresh() }
        }
        .onChange(of: detailKind) { old, new in
            // Returning from Pulse / other detail after a measure or sync.
            if old != nil, new == nil {
                Task { await service.refresh() }
            }
        }
        .refreshable {
            await service.refresh()
        }
        .sheet(isPresented: $showCalendar) {
            NavigationStack {
                DatePicker(
                    "",
                    selection: $calendarDate,
                    in: ...Date(),
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .tint(ProfileTheme.accent)
                .padding()
                .navigationTitle(L10n.Indicators.pickDate)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(L10n.Goals.done) {
                            showCalendar = false
                            Task { await service.setRangeEnd(calendarDate) }
                        }
                    }
                }
            }
            .presentationDetents([.medium, .large])
            .preferredColorScheme(.dark)
        }
        .onChange(of: service.lastError) { _, err in
            if let err { errorAlert = err }
        }
        .alert(L10n.Goals.errorTitle, isPresented: Binding(
            get: { errorAlert != nil },
            set: { if !$0 { errorAlert = nil } }
        )) {
            Button(L10n.Goals.ok, role: .cancel) { errorAlert = nil }
        } message: {
            Text(errorAlert ?? "")
        }
    }
    #endif

    #if TAMYRFLOW_BETA
    private var sleepCard: some View {
        let minutes = sleepSync.homeSleep?.minutes ?? 0
        let hasData = minutes > 0
        return IndicatorCardView(
            card: IndicatorCardModel(
                kind: .sleep,
                primaryValue: hasData ? Double(minutes) : nil,
                secondaryValue: nil,
                trendPercent: nil,
                series: []
            )
        )
    }
    #endif

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                HStack(spacing: 8) {
                    BrandLogoMark()
                    Text("TAMYR FLOW")
                        .font(AppFont.interBold(15))
                        .tracking(1.2)
                        .foregroundStyle(.white)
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

            VStack(alignment: .leading, spacing: 6) {
                Text(L10n.Indicators.screenTitle)
                    .font(AppFont.interBold(32))
                    .foregroundStyle(.white)
                Text(L10n.Indicators.subtitle)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(ProfileTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineSpacing(2)
            }
        }
    }

    // MARK: - Period / date

    private var periodPills: some View {
        HStack(spacing: 8) {
            ForEach(IndicatorsPeriod.allCases) { period in
                let selected = service.period == period
                Button {
                    Task { await service.setPeriod(period) }
                } label: {
                    Text(L10n.Indicators.periodLabel(period))
                        .font(AppFont.interBold(14))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 13)
                        .background {
                            if selected {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(
                                        LinearGradient(
                                            colors: [
                                                Color(red: 0.22, green: 0.48, blue: 1.0),
                                                ProfileTheme.accent
                                            ],
                                            startPoint: .topLeading,
                                            endPoint: .bottomTrailing
                                        )
                                    )
                                    .shadow(color: ProfileTheme.accent.opacity(0.45), radius: 10, y: 3)
                            } else {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(Color(red: 8 / 255, green: 28 / 255, blue: 56 / 255).opacity(0.75))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .strokeBorder(ProfileTheme.cardBorder.opacity(0.85), lineWidth: 1)
                                    )
                            }
                        }
                }
                .buttonStyle(.plain)
            }
        }
    }

    private var dateRangeButton: some View {
        Button {
            calendarDate = service.rangeEnd
            showCalendar = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "calendar")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(ProfileTheme.muted)
                Text(formattedRange)
                    .font(AppFont.interBold(14))
                    .foregroundStyle(.white)
                Spacer(minLength: 8)
                Image(systemName: "chevron.down")
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(ProfileTheme.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 15)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(red: 8 / 255, green: 28 / 255, blue: 56 / 255).opacity(0.75))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(ProfileTheme.cardBorder.opacity(0.85), lineWidth: 1)
                    )
            )
        }
        .buttonStyle(.plain)
    }

    private var formattedRange: String {
        let locale = Locale(identifier: LanguageStoreBootstrap.code)
        let start = service.rangeStart
        let end = service.rangeEnd
        let cal = Calendar.current

        let dayMonth: DateFormatter = {
            let f = DateFormatter()
            f.locale = locale
            f.setLocalizedDateFormatFromTemplate("d MMM")
            return f
        }()
        let dayMonthYear: DateFormatter = {
            let f = DateFormatter()
            f.locale = locale
            f.setLocalizedDateFormatFromTemplate("d MMM yyyy")
            return f
        }()

        if cal.isDate(start, equalTo: end, toGranularity: .year) {
            return "\(dayMonth.string(from: start)) – \(dayMonthYear.string(from: end))"
        }
        return "\(dayMonthYear.string(from: start)) – \(dayMonthYear.string(from: end))"
    }

    @ViewBuilder
    private func detailDestination(for kind: IndicatorKind) -> some View {
        switch kind {
        case .heartRate:
            PulsePageView(auth: auth, health: vm.healthService, ble: vm.bleService)
        case .spo2, .temperature, .bloodPressure, .steps, .sleep:
            VitalMetricPageView(
                kind: kind,
                auth: auth,
                health: vm.healthService,
                ble: vm.bleService
            )
        }
    }
}
