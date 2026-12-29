#if TAMYRFLOW_BETA
import XCTest

final class MetricDetailLogicTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 5 * 3600)!
        return calendar
    }

    private var day: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 29))!
    }

    private func sample(_ minutes: Int, _ value: Double, secondary: Double? = nil, id: String? = nil) -> MetricSample {
        MetricSample(id: id ?? "\(minutes)-\(value)", date: day.addingTimeInterval(Double(minutes) * 60), value: value, secondary: secondary)
    }

    func testPulseAxisIncludesHighPeak() {
        let axis = MetricDetailLogic.axis(kind: .pulse, values: [62, 175, 80])
        XCTAssertLessThanOrEqual(axis.minimum, 62)
        XCTAssertGreaterThanOrEqual(axis.maximum, 175)
    }

    func testSpO2AxisNeverExceeds100() {
        let axis = MetricDetailLogic.axis(kind: .spo2, values: [96, 98, 99])
        XCTAssertEqual(axis.maximum, 100)
        XCTAssertLessThanOrEqual(axis.ticks.max() ?? 0, 100)
        XCTAssertFalse(axis.ticks.contains(110))
        XCTAssertFalse(axis.ticks.contains(120))
        let low = MetricDetailLogic.axis(kind: .spo2, values: [91, 97])
        XCTAssertLessThanOrEqual(low.minimum, 91)
        XCTAssertEqual(low.maximum, 100)
    }

    func testConstantAndSingleAndEmptyAxesStayFinite() {
        let flat = MetricDetailLogic.axis(kind: .temperature, values: [36.4, 36.4])
        XCTAssertGreaterThan(flat.maximum, flat.minimum)
        XCTAssertLessThan(flat.maximum - flat.minimum, 4)
        let one = MetricDetailLogic.axis(kind: .hrv, values: [65])
        XCTAssertGreaterThan(one.maximum, one.minimum)
        let empty = MetricDetailLogic.axis(kind: .pulse, values: [])
        XCTAssertEqual(empty, MetricDetailLogic.fallbackAxis(.pulse))
    }

    func testGapsBreakTheLineAndSinglePointStays() {
        let points = MetricDetailLogic.plotPoints(
            [sample(10, 70), sample(20, 72), sample(200, 68)],
            kind: .pulse,
            period: .day,
            calendar: calendar
        )
        XCTAssertEqual(points.map(\.connected), [false, true, false])
        let single = MetricDetailLogic.plotPoints([sample(15, 71)], kind: .pulse, period: .day, calendar: calendar)
        XCTAssertEqual(single.count, 1)
        XCTAssertFalse(single[0].connected)
        XCTAssertTrue(MetricDetailLogic.plotPoints([], kind: .pulse, period: .day, calendar: calendar).isEmpty)
    }

    func testNearestPointUsesTimeAndKeepsEarlierTie() {
        let dates = [day, day.addingTimeInterval(600), day.addingTimeInterval(1200)]
        XCTAssertEqual(MetricDetailLogic.nearestIndex(dates: dates, to: day.addingTimeInterval(700)), 1)
        XCTAssertEqual(MetricDetailLogic.nearestIndex(dates: dates, to: day.addingTimeInterval(300)), 0)
        XCTAssertNil(MetricDetailLogic.nearestIndex(dates: [], to: day))
    }

    func testDateShiftAndFutureClamp() {
        let today = day
        XCTAssertFalse(MetricDetailLogic.canMoveForward(end: today, today: today, calendar: calendar))
        let yesterday = MetricDetailLogic.shift(today, period: .day, by: -1, calendar: calendar)
        XCTAssertTrue(MetricDetailLogic.canMoveForward(end: yesterday, today: today, calendar: calendar))
        let week = MetricDetailLogic.shift(today, period: .week, by: -1, calendar: calendar)
        XCTAssertEqual(calendar.dateComponents([.day], from: week, to: today).day, 7)
        XCTAssertEqual(MetricDetailLogic.clampedEnd(today.addingTimeInterval(86_400), today: today, calendar: calendar), today)
    }

    func testMidnightWindowExcludesNextDay() {
        let window = MetricDetailLogic.window(period: .day, endingOn: day, calendar: calendar)
        let samples = [
            sample(-10, 60),
            sample(0, 61),
            sample(24 * 60, 62)
        ]
        let inside = MetricDetailLogic.inWindow(samples, start: window.start, endExclusive: window.endExclusive)
        XCTAssertEqual(inside.map(\.value), [61])
    }

    func testWeekAggregateIsMarkedAndSkipsMissingDays() {
        let samples = [
            sample(60, 70),
            sample(120, 80),
            MetricSample(id: "next", date: day.addingTimeInterval(2 * 86_400 + 3600), value: 90, secondary: nil)
        ]
        let points = MetricDetailLogic.plotPoints(samples, kind: .pulse, period: .week, calendar: calendar)
        XCTAssertEqual(points.count, 2)
        XCTAssertEqual(points[0].value, 75)
        XCTAssertTrue(points[0].isAggregate)
        XCTAssertFalse(points[1].connected)
        XCTAssertFalse(MetricDetailLogic.showsClockTime(period: .week, isAggregate: true))
        XCTAssertTrue(MetricDetailLogic.showsClockTime(period: .day, isAggregate: false))
    }

    func testBloodPressureStatsKeepRealPairs() {
        let samples = [
            sample(10, 110, secondary: 75),
            sample(20, 124, secondary: 86),
            sample(30, 117, secondary: 84)
        ]
        let stats = MetricDetailLogic.stats(samples, kind: .bloodPressure)
        XCTAssertEqual(stats.minimum, 110)
        XCTAssertEqual(stats.minimumSecondary, 75)
        XCTAssertEqual(stats.maximum, 124)
        XCTAssertEqual(stats.maximumSecondary, 86)
        XCTAssertEqual(stats.average ?? 0, (110 + 124 + 117) / 3, accuracy: 0.001)
        let points = MetricDetailLogic.plotPoints(samples, kind: .bloodPressure, period: .day, calendar: calendar)
        XCTAssertEqual(points.map(\.secondary), [75, 86, 84])
    }

    func testStepsUseDailyMaximumAndHourlyDeltasOnlyWhenCumulative() {
        let cumulative = [sample(60, 100), sample(130, 250), sample(200, 400)]
        let hourly = MetricDetailLogic.hourlyStepDeltas(cumulative, calendar: calendar)
        XCTAssertEqual(hourly.map(\.steps), [150, 150])
        let broken = [sample(60, 400), sample(120, 20)]
        XCTAssertTrue(MetricDetailLogic.hourlyStepDeltas(broken, calendar: calendar).isEmpty)
        let dayPoints = MetricDetailLogic.plotPoints(broken, kind: .steps, period: .day, calendar: calendar)
        XCTAssertEqual(dayPoints.count, 1)
        XCTAssertEqual(dayPoints[0].value, 400)
        let week = MetricDetailLogic.plotPoints(cumulative, kind: .steps, period: .week, calendar: calendar)
        XCTAssertEqual(week.first?.value, 400)
        let summary = MetricDetailLogic.stepPeriodStats(dailyTotals: [400, 800])
        XCTAssertEqual(summary.total, 1200)
        XCTAssertEqual(summary.average, 600)
        XCTAssertEqual(summary.maximum, 800)
    }

    func testFutureFractionStaysInsideTheDay() {
        let end = day.addingTimeInterval(86_400)
        XCTAssertEqual(MetricDetailLogic.fraction(of: end.addingTimeInterval(3600), start: day, end: end), 1)
        XCTAssertEqual(MetricDetailLogic.fraction(of: day.addingTimeInterval(-60), start: day, end: end), 0)
        let noon = MetricDetailLogic.date(at: 0.5, start: day, end: end)
        XCTAssertEqual(noon.timeIntervalSince(day), 12 * 3600, accuracy: 1)
    }

    func testMonthTitleOnlyWhenWindowStaysInOneMonth() {
        let start = calendar.date(from: DateComponents(year: 2026, month: 12, day: 1))!
        let end = calendar.date(from: DateComponents(year: 2026, month: 12, day: 29))!
        XCTAssertEqual(MetricDetailLogic.monthTitleDate(start: start, end: end, calendar: calendar), end)
        let previous = calendar.date(from: DateComponents(year: 2026, month: 11, day: 30))!
        XCTAssertNil(MetricDetailLogic.monthTitleDate(start: previous, end: end, calendar: calendar))
    }

    func testHistoryDaysAreNewestFirstAndUnique() {
        let dates = [
            day.addingTimeInterval(3600),
            day.addingTimeInterval(7200),
            day.addingTimeInterval(-3600)
        ]
        let days = MetricDetailLogic.historyDays(dates, calendar: calendar)
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days.first, day)
    }

    func testDayStepSummaryDoesNotInventHourlyValues() {
        let totalOnly = [MetricPlotPoint(id: "steps-day", date: day, value: 4582, secondary: nil, connected: false, isAggregate: true)]
        let summary = MetricDetailLogic.stepDaySummary(points: totalOnly, dayTotal: 4582)
        XCTAssertFalse(summary.hourly)
        XCTAssertEqual(summary.average, 4582)
        let hours = [
            MetricPlotPoint(id: "a", date: day.addingTimeInterval(3600), value: 100, secondary: nil, connected: false, isAggregate: true),
            MetricPlotPoint(id: "b", date: day.addingTimeInterval(7200), value: 300, secondary: nil, connected: false, isAggregate: true)
        ]
        let hourly = MetricDetailLogic.stepDaySummary(points: hours, dayTotal: 400)
        XCTAssertTrue(hourly.hourly)
        XCTAssertEqual(hourly.average, 200)
        XCTAssertEqual(hourly.maximum, 300)
        XCTAssertEqual(hourly.total, 400)
    }

    func testFutureMeasurementsStayOutOfTheDayWindow() {
        let window = MetricDetailLogic.window(period: .day, endingOn: day, calendar: calendar)
        let future = MetricSample(id: "future", date: window.endExclusive.addingTimeInterval(60), value: 80, secondary: nil)
        let points = MetricDetailLogic.plotPoints(
            MetricDetailLogic.inWindow([sample(30, 70), future], start: window.start, endExclusive: window.endExclusive),
            kind: .pulse,
            period: .day,
            calendar: calendar
        )
        XCTAssertEqual(points.map(\.value), [70])
    }

    func testHRVPlotKeepsSDKValues() {
        let samples = [sample(10, 42), sample(20, 77)]
        let points = MetricDetailLogic.plotPoints(samples, kind: .hrv, period: .day, calendar: calendar)
        XCTAssertEqual(points.map(\.value), [42, 77])
        let stats = MetricDetailLogic.stats(samples, kind: .hrv)
        XCTAssertEqual(stats.minimum, 42)
        XCTAssertEqual(stats.maximum, 77)
        XCTAssertEqual(stats.average ?? 0, 59.5, accuracy: 0.001)
    }
}
#endif
