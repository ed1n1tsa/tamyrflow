#if TAMYRFLOW_BETA
import XCTest

final class IndicatorPresentationLogicTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 5 * 3600)!
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func testSevenThirtyAndNinetyDayWindows() {
        let end = day(2026, 12, 29)
        XCTAssertEqual(IndicatorPresentationLogic.window(days: 7, endingOn: end, calendar: calendar).start, day(2026, 12, 23))
        XCTAssertEqual(IndicatorPresentationLogic.window(days: 30, endingOn: end, calendar: calendar).start, day(2026, 11, 30))
        XCTAssertEqual(IndicatorPresentationLogic.window(days: 90, endingOn: end, calendar: calendar).start, day(2026, 10, 1))
    }

    func testPreviousPeriodHasTheSameLength() {
        let previous = IndicatorPresentationLogic.previousWindow(days: 7, endingOn: day(2026, 12, 29), calendar: calendar)
        XCTAssertEqual(previous.start, day(2026, 12, 16))
        XCTAssertEqual(previous.end, day(2026, 12, 22))
    }

    func testWindowsCrossMonthYearAndLeapDay() {
        let january = IndicatorPresentationLogic.window(days: 7, endingOn: day(2027, 1, 2), calendar: calendar)
        XCTAssertEqual(january.start, day(2026, 12, 27))
        let leap = IndicatorPresentationLogic.window(days: 7, endingOn: day(2028, 3, 2), calendar: calendar)
        XCTAssertEqual(leap.start, day(2028, 2, 25))
        XCTAssertEqual(calendar.component(.day, from: leap.start), 25)
    }

    func testFutureEndIsClampedAndMidnightKeepsTheDay() {
        let today = day(2026, 12, 29)
        XCTAssertEqual(IndicatorPresentationLogic.clampedEnd(day(2026, 12, 30), today: today, calendar: calendar), today)
        XCTAssertFalse(IndicatorPresentationLogic.canMoveForward(end: today, today: today, calendar: calendar))
        let late = calendar.date(byAdding: .hour, value: 23, to: today)!
        XCTAssertEqual(IndicatorPresentationLogic.window(days: 7, endingOn: late, calendar: calendar).end, today)
    }

    func testMissingDaysStayEmptyAndSingleValueAveragesItself() {
        let start = day(2026, 12, 23)
        let end = day(2026, 12, 29)
        let days = IndicatorPresentationLogic.alignedDays(
            start: start,
            end: end,
            values: [day(2026, 12, 26): (72, nil)],
            keepZero: false,
            calendar: calendar
        )
        XCTAssertEqual(days.count, 7)
        XCTAssertEqual(days.filter { $0.value == nil }.count, 6)
        let summary = IndicatorPresentationLogic.summary(days, periodDays: 7)
        XCTAssertEqual(summary.average, 72)
        XCTAssertEqual(summary.coveredDays, 1)
        let empty = IndicatorPresentationLogic.summary(
            IndicatorPresentationLogic.alignedDays(start: start, end: end, values: [:], keepZero: false, calendar: calendar),
            periodDays: 7
        )
        XCTAssertNil(empty.average)
        XCTAssertEqual(empty.coveredDays, 0)
    }

    func testStoredZeroStepsAreKeptAndMissingStepsAreNotZero() {
        let days = IndicatorPresentationLogic.alignedDays(
            start: day(2026, 12, 28),
            end: day(2026, 12, 29),
            values: [day(2026, 12, 28): (0, nil)],
            keepZero: true,
            calendar: calendar
        )
        XCTAssertEqual(days[0].value, 0)
        XCTAssertNil(days[1].value)
    }

    func testStepAverageUsesDailyTotalsAndDoesNotSumCumulativeReadings() {
        let totals = IndicatorPresentationLogic.dailyStepTotals([
            (day(2026, 12, 28), 400),
            (day(2026, 12, 28), 900),
            (day(2026, 12, 29), 681)
        ], calendar: calendar)
        XCTAssertEqual(totals[day(2026, 12, 28)], 900)
        let days = IndicatorPresentationLogic.alignedDays(
            start: day(2026, 12, 28),
            end: day(2026, 12, 29),
            values: totals.mapValues { ($0, nil) },
            keepZero: true,
            calendar: calendar
        )
        XCTAssertEqual(IndicatorPresentationLogic.summary(days, periodDays: 2).average, 790.5)
    }

    func testSleepAverageUsesOnlyNightsWithDuration() {
        let days = [
            IndicatorDayValue(date: day(2026, 12, 28), value: 492, secondary: nil),
            IndicatorDayValue(date: day(2026, 12, 29), value: nil, secondary: nil)
        ]
        XCTAssertEqual(IndicatorPresentationLogic.summary(days, periodDays: 2).average, 492)
    }

    func testBloodPressureAverageKeepsSeparateMeans() {
        let days = [
            IndicatorDayValue(date: day(2026, 12, 28), value: 110, secondary: 70),
            IndicatorDayValue(date: day(2026, 12, 29), value: 124, secondary: 84)
        ]
        let summary = IndicatorPresentationLogic.summary(days, periodDays: 2)
        XCTAssertEqual(summary.average, 117)
        XCTAssertEqual(summary.averageSecondary, 77)
    }

    func testComparisonRequiresCoverageAndReportsZeroChange() {
        let current = IndicatorPeriodSummary(average: 67, averageSecondary: nil, coveredDays: 5, periodDays: 7)
        let previous = IndicatorPeriodSummary(average: 70, averageSecondary: nil, coveredDays: 5, periodDays: 7)
        let compared = IndicatorPresentationLogic.comparison(current: current, previous: previous, minimumCoverage: 3)
        XCTAssertEqual(compared.delta, -3)
        XCTAssertTrue(compared.enoughData)
        let same = IndicatorPresentationLogic.comparison(
            current: IndicatorPeriodSummary(average: 70, averageSecondary: nil, coveredDays: 5, periodDays: 7),
            previous: previous,
            minimumCoverage: 3
        )
        XCTAssertEqual(same.delta, 0)
        let thin = IndicatorPresentationLogic.comparison(
            current: IndicatorPeriodSummary(average: 67, averageSecondary: nil, coveredDays: 1, periodDays: 7),
            previous: previous,
            minimumCoverage: 3
        )
        XCTAssertFalse(thin.enoughData)
        XCTAssertNil(thin.delta)
    }

    func testNearestDateAndSingleExpandedMetric() {
        let dates = [day(2026, 12, 23), day(2026, 12, 26), day(2026, 12, 29)]
        XCTAssertEqual(IndicatorPresentationLogic.nearestIndex(dates: dates, to: day(2026, 12, 26)), 1)
        XCTAssertEqual(IndicatorPresentationLogic.toggleExpanded(current: nil, tapped: .pulse), .pulse)
        XCTAssertNil(IndicatorPresentationLogic.toggleExpanded(current: .pulse, tapped: .pulse))
        XCTAssertEqual(IndicatorPresentationLogic.toggleExpanded(current: .pulse, tapped: .sleep), .sleep)
    }

    func testDownsampleKeepsExtremes() {
        let days = (0..<30).map { offset in
            IndicatorDayValue(date: day(2026, 12, 1).addingTimeInterval(Double(offset) * 86_400), value: offset == 11 ? 40 : 70, secondary: nil)
        }
        let reduced = IndicatorPresentationLogic.downsample(days, limit: 8)
        XCTAssertTrue(reduced.contains { $0.value == 40 })
        XCTAssertEqual(reduced.first?.date, days.first?.date)
        XCTAssertEqual(reduced.last?.date, days.last?.date)
    }

    func testPeriodShiftKeepsTheChosenEndUntilClamped() {
        let end = day(2026, 12, 20)
        let previous = IndicatorPresentationLogic.shiftEnd(end, days: 7, by: -1, calendar: calendar)
        XCTAssertEqual(previous, day(2026, 12, 13))
    }
}
#endif
