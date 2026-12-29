#if TAMYRFLOW_BETA
import XCTest

final class DashboardActivityLogicTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 5 * 3600)!
        calendar.firstWeekday = 2
        return calendar
    }

    private func day(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    func testWeekIsTheLastSevenCalendarDaysInOrder() {
        let days = DashboardActivityLogic.weekDays(endingOn: day(2026, 12, 29), calendar: calendar)
        XCTAssertEqual(days.map { calendar.component(.day, from: $0) }, [23, 24, 25, 26, 27, 28, 29])
        XCTAssertEqual(calendar.component(.weekday, from: days[3]), 7)
    }

    func testWeekCrossesMonthAndYear() {
        let january = DashboardActivityLogic.weekDays(endingOn: day(2027, 1, 2), calendar: calendar)
        XCTAssertEqual(january.map { calendar.component(.day, from: $0) }, [27, 28, 29, 30, 31, 1, 2])
        XCTAssertEqual(calendar.component(.month, from: january[0]), 12)
        XCTAssertEqual(calendar.component(.year, from: january[0]), 2026)
    }

    func testLeapFebruaryHasTwentyNineDays() {
        let days = DashboardActivityLogic.monthDays(containing: day(2028, 2, 10), calendar: calendar)
        XCTAssertEqual(days.count, 29)
        XCTAssertEqual(calendar.component(.day, from: days.last!), 29)
    }

    func testFutureDaysStayEmptyAndUnselectable() {
        let today = day(2026, 12, 29)
        let days = DashboardActivityLogic.monthDays(containing: today, calendar: calendar)
        let bars = DashboardActivityLogic.dayBars(days: days, totals: [today: 120], today: today, calendar: calendar)
        XCTAssertEqual(bars.count, 31)
        XCTAssertEqual(bars[28].steps, 120)
        XCTAssertNil(bars[29].steps)
        XCTAssertFalse(bars[29].selectable)
        XCTAssertTrue(bars[28].selectable)
    }

    func testMissingDayIsNotTreatedAsZero() {
        let today = day(2026, 12, 29)
        let days = DashboardActivityLogic.weekDays(endingOn: today, calendar: calendar)
        let bars = DashboardActivityLogic.dayBars(
            days: days,
            totals: [days[5]: 0, today: 99],
            today: today,
            calendar: calendar
        )
        XCTAssertNil(bars[0].steps)
        XCTAssertEqual(bars[5].steps, 0)
        XCTAssertEqual(DashboardActivityLogic.periodTotal(bars), 99)
    }

    func testBarSelectionUsesFullCategoryIncludingEndsAndZero() {
        let today = day(2026, 12, 29)
        let days = DashboardActivityLogic.weekDays(endingOn: today, calendar: calendar)
        let bars = DashboardActivityLogic.dayBars(days: days, totals: [days[0]: 0, today: 10], today: today, calendar: calendar)
        XCTAssertEqual(DashboardActivityLogic.barIndex(at: 0, width: 350, bars: bars), 0)
        XCTAssertEqual(DashboardActivityLogic.barIndex(at: 349, width: 350, bars: bars), 6)
        XCTAssertEqual(DashboardActivityLogic.barIndex(at: 10, width: 70, bars: bars), 1)
        XCTAssertEqual(bars[0].steps, 0)
    }

    func testFutureBarSelectionFallsBackToLastAvailableDay() {
        let today = day(2026, 12, 29)
        let days = DashboardActivityLogic.monthDays(containing: today, calendar: calendar)
        let bars = DashboardActivityLogic.dayBars(days: days, totals: [:], today: today, calendar: calendar)
        XCTAssertEqual(DashboardActivityLogic.barIndex(at: 300, width: 310, bars: bars), 28)
    }

    func testCumulativeHoursAreDeltasAndResetIsNotCountedTwice() {
        let samples = [
            DashboardStepSample(date: day(2026, 12, 29, hour: 8), value: 100),
            DashboardStepSample(date: day(2026, 12, 29, hour: 9), value: 250),
            DashboardStepSample(date: day(2026, 12, 29, hour: 10), value: 40),
            DashboardStepSample(date: day(2026, 12, 29, hour: 11), value: 90)
        ]
        let bars = DashboardActivityLogic.hourBars(
            samples: samples,
            day: day(2026, 12, 29),
            today: day(2026, 12, 29),
            now: day(2026, 12, 29, hour: 15),
            calendar: calendar
        )
        XCTAssertEqual(bars.count, 24)
        XCTAssertEqual(bars[9].steps, 150)
        XCTAssertEqual(bars[11].steps, 50)
        XCTAssertEqual(DashboardActivityLogic.periodTotal(bars), 200)
        XCTAssertFalse(bars[16].selectable)
        XCTAssertNil(bars[16].steps)
    }

    func testSingleDailyTotalDoesNotInventHours() {
        let bars = DashboardActivityLogic.hourBars(
            samples: [DashboardStepSample(date: day(2026, 12, 29, hour: 12), value: 1842)],
            day: day(2026, 12, 29),
            today: day(2026, 12, 29),
            now: day(2026, 12, 29, hour: 16),
            calendar: calendar
        )
        XCTAssertTrue(bars.isEmpty)
    }

    func testGoalPercentRoundsAndReportsMissingGoal() {
        XCTAssertEqual(DashboardActivityLogic.goalPercent(steps: 99, goal: 10_000), "1%")
        XCTAssertEqual(DashboardActivityLogic.goalPercent(steps: 1, goal: 10_000), "<1%")
        XCTAssertEqual(DashboardActivityLogic.goalPercent(steps: 12_000, goal: 10_000), "120%")
        XCTAssertEqual(DashboardActivityLogic.goalFill(steps: 12_000, goal: 10_000), 1)
        XCTAssertNil(DashboardActivityLogic.goalPercent(steps: 99, goal: nil))
        XCTAssertNil(DashboardActivityLogic.goalPercent(steps: 99, goal: 0))
    }

    func testRussianStepPlural() {
        XCTAssertEqual(DashboardActivityLogic.stepWord(count: 1, language: "ru", one: "шаг", few: "шага", many: "шагов"), "шаг")
        XCTAssertEqual(DashboardActivityLogic.stepWord(count: 2, language: "ru", one: "шаг", few: "шага", many: "шагов"), "шага")
        XCTAssertEqual(DashboardActivityLogic.stepWord(count: 5, language: "ru", one: "шаг", few: "шага", many: "шагов"), "шагов")
        XCTAssertEqual(DashboardActivityLogic.stepWord(count: 11, language: "ru", one: "шаг", few: "шага", many: "шагов"), "шагов")
        XCTAssertEqual(DashboardActivityLogic.stepWord(count: 21, language: "ru", one: "шаг", few: "шага", many: "шагов"), "шаг")
        XCTAssertEqual(DashboardActivityLogic.stepWord(count: 101, language: "ru", one: "шаг", few: "шага", many: "шагов"), "шаг")
        XCTAssertEqual(DashboardActivityLogic.stepWord(count: 1842, language: "ru", one: "шаг", few: "шага", many: "шагов"), "шага")
    }

    func testSparklineKeepsSingleAndEmpty() {
        XCTAssertEqual(DashboardActivityLogic.sparkline([]), [])
        XCTAssertEqual(DashboardActivityLogic.sparkline([72]), [72])
        XCTAssertEqual(DashboardActivityLogic.sparkline(Array(0..<30).map(Double.init)).count, 24)
    }

    func testMidnightKeepsTheSelectedDay() {
        let before = day(2026, 12, 29, hour: 23)
        let after = day(2026, 12, 30, hour: 0)
        XCTAssertEqual(DashboardActivityLogic.startOfDay(before, calendar: calendar), day(2026, 12, 29))
        XCTAssertEqual(DashboardActivityLogic.startOfDay(after, calendar: calendar), day(2026, 12, 30))
        XCTAssertFalse(DashboardActivityLogic.canMoveForward(end: day(2026, 12, 29), today: day(2026, 12, 29), calendar: calendar))
    }

    func testIntervalBlocksGroupByHourAndIgnoreRepeats() {
        let blocks = [
            DashboardStepBlock(date: day(2026, 12, 29, hour: 14), steps: 20),
            DashboardStepBlock(date: day(2026, 12, 29, hour: 14), steps: 20),
            DashboardStepBlock(date: calendar.date(byAdding: .minute, value: 10, to: day(2026, 12, 29, hour: 14))!, steps: 17),
            DashboardStepBlock(date: day(2026, 12, 29, hour: 16), steps: 0)
        ]
        let bars = DashboardActivityLogic.hourBarsFromIntervals(
            blocks,
            day: day(2026, 12, 29),
            today: day(2026, 12, 29),
            now: day(2026, 12, 29, hour: 18),
            calendar: calendar
        )
        XCTAssertEqual(bars.count, 24)
        XCTAssertEqual(bars[14].steps, 37)
        XCTAssertEqual(bars[16].steps, 0)
        XCTAssertEqual(bars[3].steps, 0)
        XCTAssertNil(bars[19].steps)
        XCTAssertFalse(bars[19].selectable)
        XCTAssertEqual(DashboardActivityLogic.periodTotal(bars), 37)
    }

    func testMissingStepBlocksDoNotInventHours() {
        let bars = DashboardActivityLogic.hourBarsFromIntervals(
            [DashboardStepBlock(date: day(2026, 12, 29, hour: 12), steps: nil)],
            day: day(2026, 12, 29),
            today: day(2026, 12, 29),
            now: day(2026, 12, 29, hour: 16),
            calendar: calendar
        )
        XCTAssertTrue(bars.isEmpty)
    }

    func testOneActiveHourKeepsItsPlaceOnTheDayScale() {
        let bars = DashboardActivityLogic.hourBarsFromIntervals(
            [DashboardStepBlock(date: day(2026, 12, 29, hour: 9), steps: 99)],
            day: day(2026, 12, 29),
            today: day(2026, 12, 29),
            now: day(2026, 12, 29, hour: 16),
            calendar: calendar
        )
        XCTAssertEqual(bars.count, 24)
        XCTAssertEqual(DashboardActivityLogic.barIndex(at: 0, width: 240, bars: bars), 0)
        XCTAssertEqual(DashboardActivityLogic.barIndex(at: 239, width: 240, bars: bars), 16)
        XCTAssertEqual(bars[9].steps, 99)
    }

    func testSleepFramesStayInsideTheWidth() {
        let start = day(2026, 12, 28, hour: 23)
        let spans = (0..<80).map { index in
            SleepMiniSegment(
                start: start.addingTimeInterval(Double(index) * 600),
                end: start.addingTimeInterval(Double(index + 1) * 600),
                stage: index % 3
            )
        }
        let frames = DashboardActivityLogic.sleepFrames(spans, width: 108)
        XCTAssertFalse(frames.isEmpty)
        XCTAssertGreaterThanOrEqual(frames.first?.x ?? -1, 0)
        XCTAssertLessThanOrEqual((frames.last?.x ?? 0) + (frames.last?.width ?? 0), 108.001)
        XCTAssertEqual(frames.reduce(0) { $0 + $1.width }, 108, accuracy: 0.01)
    }

    func testAdjacentEqualSleepStagesMerge() {
        let start = day(2026, 12, 28, hour: 23)
        let merged = DashboardActivityLogic.mergedSleep([
            SleepMiniSegment(start: start, end: start.addingTimeInterval(600), stage: 1),
            SleepMiniSegment(start: start.addingTimeInterval(600), end: start.addingTimeInterval(1200), stage: 1)
        ])
        XCTAssertEqual(merged.count, 1)
        XCTAssertEqual(merged[0].end, start.addingTimeInterval(1200))
    }

    func testOxygenFormattingKeepsOnePercentSign() {
        let parts = DashboardActivityLogic.oxygenParts(98)
        XCTAssertEqual(parts.number, "98")
        XCTAssertEqual(parts.unit, "%")
        XCTAssertFalse(parts.number.contains("%"))
    }

    func testHistoricalDefaultSelectsLastDayWithData() {
        let today = day(2026, 12, 29)
        let end = day(2026, 12, 22)
        let days = DashboardActivityLogic.weekDays(endingOn: end, calendar: calendar)
        let bars = DashboardActivityLogic.dayBars(days: days, totals: [days[2]: 500], today: today, calendar: calendar)
        XCTAssertEqual(DashboardActivityLogic.defaultSelection(bars: bars, today: today, calendar: calendar), bars[2].id)
    }
}
#endif
