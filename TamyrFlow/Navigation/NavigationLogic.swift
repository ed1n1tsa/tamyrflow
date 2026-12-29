import Foundation

/// Screens that can be pushed inside a tab.
enum AppRoute: Hashable {
    case pulse
    case pulseHistory
    case metric(MetricRoute)
    case metricHistory(MetricRoute)
    case sleep
    case myWatch
    case watchFaces
    case notifications
    case settings
    case syncSettings
    case appleHealth
    case editProfile
    case personalData
    case about
    case support
    case legal(LegalRoute)
    case goalsHistory
    case activityDetail(UUID)
    case hrvDiagnostics
    #if TAMYRFLOW_BETA
    case hrv
    case hrvHistory
    #endif

    enum MetricRoute: String, Hashable, CaseIterable {
        case spo2, temperature, bloodPressure, steps
    }

    enum LegalRoute: String, Hashable, CaseIterable {
        case terms, privacyPolicy, privacyControls
    }
}

enum AppModal: String, Identifiable, Hashable {
    case connectWatch
    var id: String { rawValue }
}

enum AppTab: Int, Hashable, CaseIterable {
    case home, metrics, activity, goals, profile
}

/// Navigation state of the signed-in app. Each tab keeps its own stack.
struct NavigationState: Equatable {
    private(set) var tab: AppTab = .home
    private(set) var paths: [AppTab: [AppRoute]] = [:]
    private(set) var visited: Set<AppTab> = [.home]
    private(set) var modal: AppModal?
    private(set) var scrollToTop: [AppTab: Int] = [:]
    private var afterModal: AppRoute?

    func path(_ tab: AppTab) -> [AppRoute] { paths[tab] ?? [] }

    mutating func setPath(_ path: [AppRoute], for tab: AppTab) {
        paths[tab] = path
    }

    /// Opens a screen in the current tab. A screen that is already in this stack is returned to instead of repeated.
    mutating func push(_ route: AppRoute) {
        var stack = path(tab)
        if let index = stack.firstIndex(of: route) {
            stack.removeSubrange((index + 1)...)
        } else {
            stack.append(route)
        }
        paths[tab] = stack
    }

    mutating func pop() {
        guard var stack = paths[tab], !stack.isEmpty else { return }
        stack.removeLast()
        paths[tab] = stack
    }

    mutating func popToRoot(_ target: AppTab? = nil) {
        paths[target ?? tab] = []
    }

    mutating func switchTab(_ target: AppTab) {
        tab = target
        visited.insert(target)
    }

    /// A tap on the tab bar. The active tab goes back to its root, and at the root scrolls to the top.
    mutating func tapTab(_ target: AppTab) {
        guard target == tab else {
            switchTab(target)
            return
        }
        if path(target).isEmpty {
            scrollToTop[target, default: 0] += 1
        } else {
            popToRoot(target)
        }
    }

    mutating func present(_ modal: AppModal) {
        guard self.modal == nil else { return }
        self.modal = modal
    }

    /// Closes the modal screen. `route` opens only after the dismissal has finished.
    mutating func dismissModal(then route: AppRoute? = nil) {
        afterModal = route
        modal = nil
    }

    mutating func modalDidDismiss() {
        guard let route = afterModal else { return }
        afterModal = nil
        push(route)
    }

    mutating func reset() {
        self = NavigationState()
    }
}

/// Drops answers of requests that were replaced by a newer one.
struct LatestRequest {
    private(set) var current = 0

    mutating func begin() -> Int {
        current += 1
        return current
    }

    func isCurrent(_ token: Int) -> Bool { token == current }
}

/// Keeps a date that stands for "today" on the current day. A date the user picked stays as it is.
struct DayAnchor: Equatable {
    private(set) var today: Date

    init(now: Date = Date(), calendar: Calendar = .current) {
        today = calendar.startOfDay(for: now)
    }

    /// Returns the new day when `date` followed today and the day has changed.
    mutating func advance(_ date: Date, now: Date = Date(), calendar: Calendar = .current) -> Date? {
        let newToday = calendar.startOfDay(for: now)
        guard newToday != today else { return nil }
        let followed = calendar.isDate(date, inSameDayAs: today)
        today = newToday
        return followed ? newToday : nil
    }
}

/// Limits repeated reloads of the same screen.
struct RefreshThrottle {
    let interval: TimeInterval
    private var last: Date?

    init(interval: TimeInterval) { self.interval = interval }

    mutating func shouldRun(now: Date = Date(), force: Bool = false) -> Bool {
        if !force, let last, now.timeIntervalSince(last) >= 0, now.timeIntervalSince(last) < interval { return false }
        last = now
        return true
    }

    mutating func reset() { last = nil }
}

/// Values a screen remembers while the user is signed in.
struct ScreenMemory<Value> {
    private var values: [String: Value] = [:]

    subscript(key: String) -> Value? {
        get { values[key] }
        set { values[key] = newValue }
    }

    mutating func clear() { values = [:] }
}

enum ProfileLoadState: Equatable {
    case loading
    case loaded
    case missing
    case failed
}

enum RootScreen: Equatable {
    case loading
    case signedOut
    case passwordRecovery
    case profileError
    case profileSetup
    case app
}

enum RootScreenPolicy {
    static func screen(isBootstrapping: Bool, hasSession: Bool, isRecovering: Bool, profile: ProfileLoadState, profileCompleted: Bool) -> RootScreen {
        if isBootstrapping { return .loading }
        if isRecovering { return .passwordRecovery }
        guard hasSession else { return .signedOut }
        switch profile {
        case .loading: return .loading
        case .failed: return .profileError
        case .missing: return .profileSetup
        case .loaded: return profileCompleted ? .app : .profileSetup
        }
    }
}

/// Steps of the password reset. The recovery session alone never opens the app.
struct PasswordRecoveryFlow: Equatable {
    enum Step: Equatable {
        case email
        case code
        case newPassword
        case done
    }

    private(set) var step: Step = .email
    private(set) var email = ""

    init(email: String = "") { self.email = email }

    /// After a restart with an unfinished reset the user continues with the new password.
    static func resumed() -> PasswordRecoveryFlow {
        var flow = PasswordRecoveryFlow()
        flow.step = .newPassword
        return flow
    }

    mutating func codeSent(to email: String) {
        guard step == .email || step == .code else { return }
        self.email = email
        step = .code
    }

    mutating func codeVerified() {
        guard step == .code else { return }
        step = .newPassword
    }

    mutating func passwordSaved() {
        guard step == .newPassword else { return }
        step = .done
    }

    /// Returns true when the flow is over and the caller should leave it.
    mutating func back() -> Bool {
        switch step {
        case .code:
            step = .email
            return false
        case .email, .newPassword, .done:
            return true
        }
    }

    var cancelSignsOut: Bool { step == .newPassword }
}
