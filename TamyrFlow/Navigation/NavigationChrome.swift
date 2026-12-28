#if TAMYRFLOW_BETA
import Combine
import SwiftUI
import UIKit

// MARK: - System back swipe

/// Keeps the system edge swipe of one navigation controller working while the navigation bar is hidden.
struct BackSwipeEnabler: UIViewControllerRepresentable {
    let mayLeave: () -> Bool

    func makeUIViewController(context: Context) -> Controller { Controller() }

    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.mayLeave = mayLeave
        controller.install()
    }

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.uninstall()
    }

    final class Controller: UIViewController, UIGestureRecognizerDelegate {
        var mayLeave: () -> Bool = { true }
        private weak var navigation: UINavigationController?
        private weak var originalDelegate: UIGestureRecognizerDelegate?

        override func loadView() {
            view = UIView()
            view.isUserInteractionEnabled = false
            view.backgroundColor = .clear
        }

        override func didMove(toParent parent: UIViewController?) {
            super.didMove(toParent: parent)
            install()
        }

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            install()
        }

        func install() {
            guard let found = navigationController ?? Self.find(in: parent),
                  let gesture = found.interactivePopGestureRecognizer else { return }
            if gesture.delegate !== self {
                navigation = found
                originalDelegate = gesture.delegate
                gesture.delegate = self
            }
            gesture.isEnabled = true
        }

        func uninstall() {
            guard let gesture = navigation?.interactivePopGestureRecognizer, gesture.delegate === self else { return }
            gesture.delegate = originalDelegate
        }

        private static func find(in root: UIViewController?) -> UINavigationController? {
            guard let root else { return nil }
            if let navigation = root as? UINavigationController { return navigation }
            for child in root.children {
                if let found = find(in: child) { return found }
            }
            return nil
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let navigation, navigation.viewControllers.count > 1,
                  navigation.transitionCoordinator == nil,
                  navigation.presentedViewController == nil else { return false }
            return mayLeave()
        }

        /// Other pans wait until the edge swipe has decided.
        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && !(other is UIScreenEdgePanGestureRecognizer)
        }
    }
}

// MARK: - Scroll to top

/// Scrolls the main vertical scroll view of a tab root to the top.
struct ScrollToTopTrigger: UIViewRepresentable {
    let count: Int

    func makeCoordinator() -> Coordinator { Coordinator(count: count) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.isUserInteractionEnabled = false
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        guard context.coordinator.count != count else { return }
        context.coordinator.count = count
        var root: UIView = view
        while let parent = root.superview, !(parent.next is UINavigationController) {
            root = parent
            if parent.next is UIViewController { break }
        }
        guard let scroll = Self.largestScrollView(in: root) else { return }
        let top = CGPoint(x: scroll.contentOffset.x, y: -scroll.adjustedContentInset.top)
        scroll.setContentOffset(top, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private static func largestScrollView(in view: UIView) -> UIScrollView? {
        var best: UIScrollView?
        var queue = [view]
        while let next = queue.popLast() {
            if let scroll = next as? UIScrollView, !(scroll is UITextView), scroll.bounds.height > 200 {
                if best == nil || scroll.bounds.height > best!.bounds.height { best = scroll }
                continue
            }
            queue.append(contentsOf: next.subviews)
        }
        return best
    }

    final class Coordinator {
        var count: Int
        init(count: Int) { self.count = count }
    }
}

// MARK: - Chart scrubbing

/// Tap selects a point and a sideways drag scrubs. Vertical drags stay with the scroll view,
/// and the system edge swipe goes first.
struct ChartScrubOverlay: UIViewRepresentable {
    let onSelect: (CGFloat) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(onSelect: onSelect) }

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .clear
        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handle(_:)))
        let pan = UIPanGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handle(_:)))
        pan.delegate = context.coordinator
        pan.maximumNumberOfTouches = 1
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(pan)
        return view
    }

    func updateUIView(_ view: UIView, context: Context) {
        context.coordinator.onSelect = onSelect
    }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var onSelect: (CGFloat) -> Void
        init(onSelect: @escaping (CGFloat) -> Void) { self.onSelect = onSelect }

        @objc func handle(_ gesture: UIGestureRecognizer) {
            guard let view = gesture.view else { return }
            switch gesture.state {
            case .began, .changed, .ended:
                onSelect(gesture.location(in: view).x)
            default:
                break
            }
        }

        func gestureRecognizerShouldBegin(_ gestureRecognizer: UIGestureRecognizer) -> Bool {
            guard let pan = gestureRecognizer as? UIPanGestureRecognizer, let view = pan.view else { return true }
            let velocity = pan.velocity(in: view)
            return abs(velocity.x) > abs(velocity.y) * 1.5
        }

        func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer, shouldRequireFailureOf other: UIGestureRecognizer) -> Bool {
            other is UIScreenEdgePanGestureRecognizer
        }
    }
}

// MARK: - Header

struct AppBackButton: View {
    var systemImage = "chevron.left"
    var label: String = L10n.Nav.back
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 16, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 40, height: 40)
                .background(
                    Circle()
                        .fill(ProfileTheme.cardFill)
                        .overlay(Circle().strokeBorder(ProfileTheme.cardBorder, lineWidth: 1))
                )
                .frame(width: 44, height: 44)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// Back for a pushed screen through the router, or dismiss when the screen is shown on its own.
struct AppHeaderBackButton: View {
    @Environment(\.appRouter) private var router
    @Environment(\.dismiss) private var dismiss
    @Environment(\.isModalScreen) private var isModal

    var body: some View {
        if isModal || router == nil {
            AppBackButton(systemImage: "xmark", label: L10n.Nav.close) { dismiss() }
        } else {
            AppBackButton { router?.pop() }
        }
    }
}

private struct ModalScreenKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    var isModalScreen: Bool {
        get { self[ModalScreenKey.self] }
        set { self[ModalScreenKey.self] = newValue }
    }
}

// MARK: - Helpers

enum AppMotion {
    static func run(_ animation: Animation = .easeInOut(duration: 0.22), _ body: () -> Void) {
        if UIAccessibility.isReduceMotionEnabled {
            body()
        } else {
            withAnimation(animation, body)
        }
    }
}

enum Keyboard {
    static func hide() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    }
}

extension View {
    /// At least 44×44 pt to tap without changing the look.
    func tapTarget(_ size: CGFloat = 44) -> some View {
        frame(minWidth: size, minHeight: size).contentShape(Rectangle())
    }

    /// A "Done" button above the keyboard.
    func keyboardDoneButton() -> some View {
        safeAreaInset(edge: .bottom, spacing: 0) { KeyboardDoneBar() }
    }

    func leaveGuard(_ route: AppRoute, isActive: Bool, ask: @escaping () -> Void) -> some View {
        modifier(LeaveGuardModifier(route: route, isActive: isActive, ask: ask))
    }

    func onReturnToRoot(_ tab: MainTab, _ action: @escaping () -> Void) -> some View {
        background(ReturnToRootObserver(tab: tab, action: action))
    }

    func onTabActivated(_ tab: MainTab, _ action: @escaping () -> Void) -> some View {
        background(TabActivatedObserver(tab: tab, action: action))
    }

    func autoHide(_ value: Binding<String?>, after seconds: Double = 3) -> some View {
        task(id: value.wrappedValue) {
            guard value.wrappedValue != nil else { return }
            try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
            guard !Task.isCancelled else { return }
            AppMotion.run { value.wrappedValue = nil }
        }
    }

    func refreshOnReturn(_ action: @escaping () -> Void) -> some View {
        onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in action() }
            .onReceive(NotificationCenter.default.publisher(for: UIApplication.willEnterForegroundNotification)) { _ in action() }
    }
}

private struct ReturnToRootObserver: View {
    let tab: MainTab
    let action: () -> Void
    @Environment(\.appRouter) private var router

    var body: some View {
        if let router {
            Inner(router: router, tab: tab, action: action)
        }
    }

    private struct Inner: View {
        @ObservedObject var router: AppRouter
        let tab: MainTab
        let action: () -> Void

        var body: some View {
            Color.clear
                .onChange(of: router.depth(tab)) { old, new in
                    if old > 0, new == 0 { action() }
                }
        }
    }
}

private struct TabActivatedObserver: View {
    let tab: MainTab
    let action: () -> Void
    @Environment(\.appRouter) private var router

    var body: some View {
        if let router {
            Inner(router: router, tab: tab, action: action)
        }
    }

    private struct Inner: View {
        @ObservedObject var router: AppRouter
        let tab: MainTab
        let action: () -> Void

        var body: some View {
            Color.clear
                .onChange(of: router.tab) { _, new in
                    if new == tab { action() }
                }
        }
    }
}

private struct LeaveGuardModifier: ViewModifier {
    let route: AppRoute
    let isActive: Bool
    let ask: () -> Void
    @Environment(\.appRouter) private var router
    @Environment(\.currentTab) private var tab

    func body(content: Content) -> some View {
        content
            .onChange(of: isActive, initial: true) { _, active in
                router?.setLeaveGuard(route, in: tab, active ? ask : nil)
            }
            .onAppear { router?.setLeaveGuard(route, in: tab, isActive ? ask : nil) }
    }
}

private struct KeyboardDoneBar: View {
    @State private var isVisible = false

    var body: some View {
        Group {
            if isVisible {
                HStack {
                    Spacer()
                    Button(L10n.Nav.done) { Keyboard.hide() }
                        .font(AppFont.interBold(15))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(minHeight: 44)
                }
                .background(ProfileTheme.page.opacity(0.96))
            } else {
                Color.clear.frame(height: 0)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in isVisible = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in isVisible = false }
    }
}

/// Inline message for a failed load. Stays on its own screen.
struct InlineErrorBanner: View {
    let message: String
    var retry: (() -> Void)?
    var close: (() -> Void)?

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(AppTheme.warning)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 6) {
                Text(message)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
                if let retry {
                    Button(L10n.Nav.retry, action: retry)
                        .font(AppFont.interBold(13))
                        .foregroundStyle(ProfileTheme.accentSoft)
                        .frame(minHeight: 32)
                }
            }
            Spacer(minLength: 0)
            if let close {
                Button(action: close) {
                    Image(systemName: "xmark")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(ProfileTheme.muted)
                        .tapTarget()
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Nav.close)
                .padding(-10)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 16, style: .continuous)
                .fill(Color(red: 0.16, green: 0.08, blue: 0.14).opacity(0.95))
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(AppTheme.danger.opacity(0.5), lineWidth: 1))
        )
    }
}
#endif
