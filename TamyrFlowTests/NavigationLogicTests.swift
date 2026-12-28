import XCTest

final class NavigationLogicTests: XCTestCase {
    func testEachTabKeepsItsOwnStack() {
        var state = NavigationState()
        state.push(.pulse)
        state.switchTab(.metrics)
        XCTAssertEqual(state.path(.metrics), [])
        state.push(.pulse)
        state.push(.pulseHistory)
        state.pop()
        XCTAssertEqual(state.path(.metrics), [.pulse])
        state.switchTab(.home)
        XCTAssertEqual(state.path(.home), [.pulse])
        state.pop()
        XCTAssertEqual(state.path(.home), [])
        XCTAssertEqual(state.path(.metrics), [.pulse])
    }

    func testVisitedTabsStay() {
        var state = NavigationState()
        XCTAssertEqual(state.visited, [.home])
        state.switchTab(.goals)
        state.switchTab(.home)
        XCTAssertEqual(state.visited, [.home, .goals])
    }

    func testRepeatedRouteReturnsToTheOpenOne() {
        var state = NavigationState()
        state.push(.pulse)
        state.push(.myWatch)
        state.push(.pulse)
        XCTAssertEqual(state.path(.home), [.pulse])
        state.push(.pulse)
        XCTAssertEqual(state.path(.home), [.pulse])
    }

    func testPopAndPopToRoot() {
        var state = NavigationState()
        state.pop()
        XCTAssertEqual(state.path(.home), [])
        state.push(.myWatch)
        state.push(.settings)
        state.push(.appleHealth)
        state.pop()
        XCTAssertEqual(state.path(.home), [.myWatch, .settings])
        state.popToRoot()
        XCTAssertEqual(state.path(.home), [])
    }

    func testTappingTheActiveTab() {
        var state = NavigationState()
        state.switchTab(.profile)
        state.push(.settings)
        state.tapTab(.home)
        XCTAssertEqual(state.tab, .home)
        XCTAssertEqual(state.path(.profile), [.settings])
        state.tapTab(.profile)
        state.tapTab(.profile)
        XCTAssertEqual(state.path(.profile), [])
        XCTAssertNil(state.scrollToTop[.profile])
        state.tapTab(.profile)
        XCTAssertEqual(state.scrollToTop[.profile], 1)
    }

    func testRouteAfterModalWaitsForDismissal() {
        var state = NavigationState()
        state.present(.connectWatch)
        XCTAssertEqual(state.modal, .connectWatch)
        state.dismissModal(then: .myWatch)
        XCTAssertNil(state.modal)
        XCTAssertEqual(state.path(.home), [])
        state.modalDidDismiss()
        XCTAssertEqual(state.path(.home), [.myWatch])
        state.modalDidDismiss()
        XCTAssertEqual(state.path(.home), [.myWatch])
    }

    func testResetClearsEverything() {
        var state = NavigationState()
        state.switchTab(.goals)
        state.push(.goalsHistory)
        state.reset()
        XCTAssertEqual(state, NavigationState())
    }

    func testOnlyTheLatestRequestCounts() {
        var requests = LatestRequest()
        let first = requests.begin()
        let second = requests.begin()
        XCTAssertFalse(requests.isCurrent(first))
        XCTAssertTrue(requests.isCurrent(second))
    }

    func testTodayMovesAfterMidnightAndPickedDatesStay() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let day = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28))!
        let next = calendar.date(byAdding: .day, value: 1, to: day)!
        let picked = calendar.date(byAdding: .day, value: -5, to: day)!

        var anchor = DayAnchor(now: day, calendar: calendar)
        XCTAssertNil(anchor.advance(day, now: day.addingTimeInterval(3600), calendar: calendar))
        XCTAssertEqual(anchor.advance(day, now: next, calendar: calendar), next)

        var other = DayAnchor(now: day, calendar: calendar)
        XCTAssertNil(other.advance(picked, now: next, calendar: calendar))
    }

    func testRefreshThrottleAndMemory() {
        var throttle = RefreshThrottle(interval: 30)
        let now = Date()
        XCTAssertTrue(throttle.shouldRun(now: now))
        XCTAssertFalse(throttle.shouldRun(now: now.addingTimeInterval(10)))
        XCTAssertTrue(throttle.shouldRun(now: now.addingTimeInterval(31)))

        var memory = ScreenMemory<String>()
        memory["pulse"] = "month"
        XCTAssertEqual(memory["pulse"], "month")
        memory.clear()
        XCTAssertNil(memory["pulse"])
    }

    func testPasswordRecoverySteps() {
        var flow = PasswordRecoveryFlow()
        flow.codeVerified()
        XCTAssertEqual(flow.step, .email)
        flow.codeSent(to: "a@b.c")
        XCTAssertEqual(flow.step, .code)
        XCTAssertFalse(flow.back())
        XCTAssertEqual(flow.step, .email)
        flow.codeSent(to: "a@b.c")
        flow.codeVerified()
        XCTAssertEqual(flow.step, .newPassword)
        XCTAssertTrue(flow.cancelSignsOut)
        flow.passwordSaved()
        XCTAssertEqual(flow.step, .done)
        XCTAssertEqual(PasswordRecoveryFlow.resumed().step, .newPassword)
    }

    func testRootScreen() {
        func screen(_ session: Bool, _ recovering: Bool = false, _ profile: ProfileLoadState = .loaded, _ completed: Bool = true) -> RootScreen {
            RootScreenPolicy.screen(isBootstrapping: false, hasSession: session, isRecovering: recovering, profile: profile, profileCompleted: completed)
        }
        XCTAssertEqual(screen(false), .signedOut)
        XCTAssertEqual(screen(true, true), .passwordRecovery)
        XCTAssertEqual(screen(true, false, .loading), .loading)
        XCTAssertEqual(screen(true, false, .failed), .profileError)
        XCTAssertEqual(screen(true, false, .missing), .profileSetup)
        XCTAssertEqual(screen(true, false, .loaded, false), .profileSetup)
        XCTAssertEqual(screen(true), .app)
    }
}
