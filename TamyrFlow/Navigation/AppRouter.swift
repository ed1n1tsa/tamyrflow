#if TAMYRFLOW_BETA
import Combine
import SwiftUI

extension MainTab {
    var appTab: AppTab { AppTab(rawValue: rawValue) ?? .home }
    init(_ tab: AppTab) { self = MainTab(rawValue: tab.rawValue) ?? .home }
}

extension AppRoute {
    static func indicator(_ kind: IndicatorKind) -> AppRoute {
        switch kind {
        case .heartRate: return .pulse
        case .sleep: return .sleep
        case .spo2: return .metric(.spo2)
        case .temperature: return .metric(.temperature)
        case .bloodPressure: return .metric(.bloodPressure)
        case .steps: return .metric(.steps)
        }
    }

    var indicatorKind: IndicatorKind? {
        switch self {
        case .pulse: return .heartRate
        case .sleep: return .sleep
        case .metric(let metric), .metricHistory(let metric): return IndicatorKind(rawValue: metric.rawValue)
        default: return nil
        }
    }
}

/// Owns the tabs and their stacks for one signed-in session.
@MainActor
final class AppRouter: ObservableObject {
    @Published private(set) var state = NavigationState()

    /// Services of the open detail screens, so a history screen reads the same data as its parent.
    private var pulseServices: [AppTab: PulseService] = [:]
    private var metricServices: [AppTab: [AppRoute.MetricRoute: VitalMetricService]] = [:]
    private var periods = ScreenMemory<PulsePeriod>()
    /// Day last shown on the sleep screen during this session.
    var sleepDate: Date?
    var hrvPeriod: PulsePeriod? {
        get { periods["hrv"] }
        set { periods["hrv"] = newValue }
    }
    private var leaveGuards: [AppTab: (route: AppRoute, ask: () -> Void)] = [:]

    var tab: MainTab { MainTab(state.tab) }

    func isVisited(_ tab: MainTab) -> Bool { state.visited.contains(tab.appTab) }
    func depth(_ tab: MainTab) -> Int { state.path(tab.appTab).count }
    func scrollToTopCount(_ tab: MainTab) -> Int { state.scrollToTop[tab.appTab] ?? 0 }

    func pathBinding(_ tab: MainTab) -> Binding<[AppRoute]> {
        Binding(
            get: { self.state.path(tab.appTab) },
            set: { path in
                guard path != self.state.path(tab.appTab) else { return }
                self.update { $0.setPath(path, for: tab.appTab) }
            }
        )
    }

    var tabBinding: Binding<MainTab> {
        Binding(get: { self.tab }, set: { self.switchTab($0) })
    }

    var modalBinding: Binding<AppModal?> {
        Binding(
            get: { self.state.modal },
            set: { if $0 == nil, self.state.modal != nil { self.dismissModal() } }
        )
    }

    func push(_ route: AppRoute) {
        if let guardItem = leaveGuards[state.tab], state.path(state.tab).last == guardItem.route {
            guardItem.ask()
            return
        }
        update { $0.push(route) }
    }

    /// Back from the top screen. A screen with unsaved work or a running measurement asks first.
    func pop() {
        if let guardItem = leaveGuards[state.tab], state.path(state.tab).last == guardItem.route {
            guardItem.ask()
            return
        }
        update { $0.pop() }
    }

    func popWithoutAsking() {
        leaveGuards[state.tab] = nil
        update { $0.pop() }
    }

    func popToRoot() { update { $0.popToRoot() } }
    func switchTab(_ tab: MainTab) { update { $0.switchTab(tab.appTab) } }
    func tapTab(_ tab: MainTab) { update { $0.tapTab(tab.appTab) } }
    func present(_ modal: AppModal) { update { $0.present(modal) } }
    func dismissModal(then route: AppRoute? = nil) { update { $0.dismissModal(then: route) } }
    func modalDidDismiss() { update { $0.modalDidDismiss() } }

    func reset() {
        leaveGuards = [:]
        periods.clear()
        sleepDate = nil
        update { $0.reset() }
    }

    // MARK: - Leaving a screen

    func setLeaveGuard(_ route: AppRoute, in tab: MainTab, _ ask: (() -> Void)?) {
        if let ask {
            leaveGuards[tab.appTab] = (route, ask)
        } else if leaveGuards[tab.appTab]?.route == route {
            leaveGuards[tab.appTab] = nil
        }
    }

    /// False when the top screen of `tab` wants to ask before leaving.
    func mayLeaveBySwipe(_ tab: MainTab) -> Bool {
        guard let guardItem = leaveGuards[tab.appTab], state.path(tab.appTab).last == guardItem.route else { return true }
        let ask = guardItem.ask
        Task { @MainActor in ask() }
        return false
    }

    // MARK: - Detail services

    /// Opens a metric. The first time it starts with the period chosen on the list it came from.
    func push(_ route: AppRoute, initialPeriod period: PulsePeriod) {
        let key: String?
        switch route {
        case .pulse: key = "pulse"
        case .hrv: key = "hrv"
        case .metric(let metric): key = metric.rawValue
        default: key = nil
        }
        if let key, periods[key] == nil { periods[key] = period }
        push(route)
    }

    func pulseService(in tab: MainTab, make: () -> PulseService) -> PulseService {
        if let service = pulseServices[tab.appTab] { return service }
        let service = make()
        if let period = periods["pulse"] { service.period = period }
        pulseServices[tab.appTab] = service
        return service
    }

    func metricService(_ metric: AppRoute.MetricRoute, in tab: MainTab, make: () -> VitalMetricService) -> VitalMetricService {
        if let service = metricServices[tab.appTab]?[metric] { return service }
        let service = make()
        if let period = periods[metric.rawValue] { service.period = period }
        metricServices[tab.appTab, default: [:]][metric] = service
        return service
    }

    private func update(_ change: (inout NavigationState) -> Void) {
        var next = state
        change(&next)
        guard next != state else { return }
        state = next
        releaseClosedScreens()
    }

    private func releaseClosedScreens() {
        for tab in AppTab.allCases {
            let stack = state.path(tab)
            if let service = pulseServices[tab], !stack.contains(.pulse) {
                periods["pulse"] = service.period
                pulseServices[tab] = nil
            }
            if let services = metricServices[tab] {
                for (metric, service) in services where !stack.contains(.metric(metric)) {
                    periods[metric.rawValue] = service.period
                    metricServices[tab]?[metric] = nil
                }
            }
            if let guardItem = leaveGuards[tab], !stack.contains(guardItem.route) {
                leaveGuards[tab] = nil
            }
        }
    }
}

private struct CurrentTabKey: EnvironmentKey {
    static let defaultValue = MainTab.home
}

private struct AppRouterKey: EnvironmentKey {
    static let defaultValue: AppRouter? = nil
}

extension EnvironmentValues {
    var currentTab: MainTab {
        get { self[CurrentTabKey.self] }
        set { self[CurrentTabKey.self] = newValue }
    }

    /// Optional so screens shown outside the tabs, such as legal documents before sign-in, still work.
    var appRouter: AppRouter? {
        get { self[AppRouterKey.self] }
        set { self[AppRouterKey.self] = newValue }
    }
}
#endif
