#if TAMYRFLOW_BETA
import SwiftUI

/// Five tabs, each with its own stack. A tab is created on its first visit and then kept.
struct BetaRootTabView: View {
    @EnvironmentObject private var vm: BluetoothViewModel
    @EnvironmentObject private var auth: AuthService
    @EnvironmentObject private var language: LanguageStore

    @StateObject private var router = AppRouter()
    @StateObject private var goals: GoalsService
    @StateObject private var activity: ActivityService
    @State private var dismissedError: String?

    init(auth: AuthService) {
        _goals = StateObject(wrappedValue: GoalsService(auth: auth))
        _activity = StateObject(wrappedValue: ActivityService(auth: auth))
    }

    var body: some View {
        let _ = language.revision
        ZStack {
            ForEach(MainTab.allCases, id: \.self) { tab in
                if router.isVisited(tab) {
                    let isActive = router.tab == tab
                    tabStack(tab)
                        .opacity(isActive ? 1 : 0)
                        .allowsHitTesting(isActive)
                        .accessibilityHidden(!isActive)
                        .zIndex(isActive ? 1 : 0)
                }
            }
        }
        .environment(\.appRouter, router)
        .environmentObject(goals)
        .environment(\.locale, Locale(identifier: language.code.bundleCode))
        .fullScreenCover(item: router.modalBinding, onDismiss: { router.modalDidDismiss() }) { modal in
            switch modal {
            case .connectWatch:
                WatchConnectFlowView(
                    onFinished: { router.dismissModal() },
                    onOpenMyWatch: { router.dismissModal(then: .myWatch) }
                )
                .environmentObject(vm)
                .environmentObject(language)
            }
        }
        .overlay {
            if let hud = vm.healthService.measurementHUD {
                MeasurementHUDView(state: hud) {
                    vm.healthService.dismissMeasurementOverlay()
                }
                .transition(.opacity)
                .zIndex(2000)
            }
        }
        .overlay(alignment: .top) { errorBanner }
    }

    private func tabStack(_ tab: MainTab) -> some View {
        NavigationStack(path: router.pathBinding(tab)) {
            root(tab)
                .safeAreaInset(edge: .bottom, spacing: 0) {
                    BetaTabBar(router: router)
                }
                .ignoresSafeArea(.keyboard, edges: .bottom)
                .toolbar(.hidden, for: .navigationBar)
                .background {
                    ZStack {
                        BackSwipeEnabler { [weak router] in router?.mayLeaveBySwipe(tab) ?? true }
                        ScrollToTopTrigger(count: router.scrollToTopCount(tab))
                    }
                    .frame(width: 0, height: 0)
                    .accessibilityHidden(true)
                }
                .navigationDestination(for: AppRoute.self) { route in
                    destination(route, in: tab)
                        .toolbar(.hidden, for: .navigationBar)
                        .environment(\.currentTab, tab)
                        .environment(\.appRouter, router)
                        .environmentObject(goals)
                }
        }
        .environment(\.currentTab, tab)
    }

    @ViewBuilder
    private func root(_ tab: MainTab) -> some View {
        switch tab {
        case .home: DashboardPage(selectedTab: router.tabBinding, auth: auth)
        case .metrics: IndicatorsPageView(auth: auth, isActive: router.tab == .metrics)
        case .activity: ActivityPageView(service: activity, selectedTab: router.tabBinding)
        case .goals: GoalsPageView(service: goals)
        case .profile: ProfilePage(selectedTab: router.tabBinding, goals: goals)
        }
    }

    @ViewBuilder
    private func destination(_ route: AppRoute, in tab: MainTab) -> some View {
        switch route {
        case .pulse:
            PulsePageView(service: pulseService(tab))
        case .pulseHistory:
            MetricPulseHistoryPage(service: pulseService(tab))
        case .metric(let metric):
            VitalMetricPageView(service: metricService(metric, tab))
        case .metricHistory(let metric):
            MetricVitalHistoryPage(service: metricService(metric, tab))
        case .sleep:
            SleepMetricPageView()
        case .myWatch:
            MyWatchPage()
        case .watchFaces:
            WatchFacesPageView()
        case .notifications:
            NotificationsPage()
        case .settings:
            AppSettingsView()
        case .syncSettings:
            AppSettingsView(focus: .sync)
        case .appleHealth:
            AppleHealthSettingsView()
        case .editProfile:
            EditProfileView()
        case .personalData:
            PersonalDataView()
        case .about:
            AboutAppView()
        case .support:
            SupportPageView()
        case .legal(let kind):
            LegalDocumentView(kind: kind == .terms ? .terms : (kind == .privacyPolicy ? .privacyPolicy : .privacyControls))
        case .goalsHistory:
            GoalsHistoryView(service: goals)
        case .hrv:
            HRVPageView()
        case .hrvHistory:
            MetricHRVHistoryPage()
        case .hrvDiagnostics:
            HRVDiagnosticsView()
        case .activityDetail(let id):
            ActivityDetailView(service: activity, entryID: id)
        }
    }

    private func pulseService(_ tab: MainTab) -> PulseService {
        router.pulseService(in: tab) { PulseService(auth: auth, health: vm.healthService, ble: vm.bleService) }
    }

    private func metricService(_ metric: AppRoute.MetricRoute, _ tab: MainTab) -> VitalMetricService {
        router.metricService(metric, in: tab) {
            VitalMetricService(kind: IndicatorKind(rawValue: metric.rawValue) ?? .steps, auth: auth, health: vm.healthService, ble: vm.bleService)
        }
    }

    @ViewBuilder
    private var errorBanner: some View {
        let error = vm.healthService.lastError ?? vm.bleService.errorText
        Group {
            if let error, error != dismissedError {
                InlineErrorBanner(message: error, close: { dismissedError = error })
                    .padding(.horizontal, 16)
                    .padding(.top, 8)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: error) {
                        try? await Task.sleep(nanoseconds: 6_000_000_000)
                        guard !Task.isCancelled else { return }
                        AppMotion.run { dismissedError = error }
                    }
            }
        }
        .onChange(of: error) { _, new in
            if new == nil { dismissedError = nil }
        }
    }
}

private struct BetaTabBar: View {
    @ObservedObject var router: AppRouter
    @EnvironmentObject private var language: LanguageStore

    var body: some View {
        let _ = language.revision
        HStack(spacing: 0) {
            ForEach(MainTab.allCases, id: \.self) { tab in
                let isSelected = router.tab == tab
                Button {
                    router.tapTab(tab)
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.systemImage)
                            .font(.system(size: 22, weight: .semibold))
                            .frame(width: 36, height: 28)
                        Text(title(for: tab))
                            .font(.system(size: 11, weight: .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                            .foregroundStyle(isSelected ? Color.white : Color(red: 142 / 255, green: 155 / 255, blue: 179 / 255))
                    }
                    .foregroundStyle(isSelected ? Color(red: 52 / 255, green: 120 / 255, blue: 255 / 255) : Color(red: 142 / 255, green: 155 / 255, blue: 179 / 255))
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(title(for: tab))
                .accessibilityAddTraits(isSelected ? [.isSelected] : [])
                .accessibilityShowsLargeContentViewer {
                    Label(title(for: tab), systemImage: tab.systemImage)
                }
            }
        }
        .padding(.horizontal, 8)
        .padding(.top, 6)
        .padding(.bottom, 4)
        .frame(minHeight: ProfileTheme.tabBarHeight)
        .dynamicTypeSize(...DynamicTypeSize.xLarge)
        .background {
            Color(red: 4 / 255, green: 14 / 255, blue: 35 / 255)
                .overlay(alignment: .top) {
                    Rectangle()
                        .fill(Color(red: 41 / 255, green: 53 / 255, blue: 77 / 255))
                        .frame(height: 0.5)
                }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    private func title(for tab: MainTab) -> String {
        switch tab {
        case .home: return L10n.Tab.home
        case .metrics: return L10n.Tab.metrics
        case .activity: return L10n.Tab.activity
        case .goals: return L10n.Tab.goals
        case .profile: return L10n.Tab.profile
        }
    }
}
#endif
