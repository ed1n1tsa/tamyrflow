#if TAMYRFLOW_BETA
import XCTest

final class HRVHistoryLogicTests: XCTestCase {
    private typealias L = HRVHistoryLogic
    private let calendar = HRVDiagnosticsLogic.calendar(timeZone: TimeZone(secondsFromGMT: 5 * 3600)!)
    private var root: URL!

    override func setUp() {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: root)
    }

    private func date(_ day: Int, _ hour: Int = 12, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private func sample(_ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ value: Double = 50) -> HRVSample {
        let at = date(day, hour, minute)
        return HRVSample(recordedAt: at, value: value, clock: HRVDiagnosticsLogic.stamp(at, calendar: calendar))
    }

    private func parse(_ rows: [[String: Any]], day: Int = 28) -> [HRVSample] {
        let summary = HRVDiagnosticsLogic.summarize([(start: date(day, 0), rows: rows)], now: date(28, 23), calendar: calendar)
        return L.samples(from: summary, calendar: calendar)
    }

    func testParsingKeepsOnlyMeasurements() {
        let samples = parse([
            ["time": "10:00", "hrvValue": "0"],
            ["time": "10:05", "hrvValue": "48", "hearts": ["80", "82"] as [Any]],
            ["time": "10:05", "hrvValue": "48"],
            ["time": "10:15"],
            ["hrvValue": "40"],
        ])
        XCTAssertEqual(samples, [sample(28, 10, 5, 48)])
    }

    func testMergeIsIdempotentAndKeepsOlderDays() {
        let now = date(28, 20)
        let old = [sample(20), sample(27)]
        let incoming = [sample(27), sample(28)]
        let once = L.merge(old, incoming, now: now)
        XCTAssertEqual(once, [sample(20), sample(27), sample(28)])
        XCTAssertEqual(L.merge(once, incoming, now: now), once)
        XCTAssertEqual(L.merge(once, [], now: now), once)
    }

    func testMergeDropsInvalidAndExpiredAndKeepsFirstTimestamp() {
        let now = date(28, 20)
        let saved = sample(28, 10)
        var moved = saved
        moved.recordedAt = saved.recordedAt.addingTimeInterval(-3600)
        let expired = HRVSample(recordedAt: now.addingTimeInterval(-Double(L.keptDays + 1) * 86_400), value: 50, clock: "old")
        let zero = sample(28, 11, 0, 0)
        XCTAssertEqual(L.merge([saved, expired], [moved, zero], now: now), [saved])
    }

    func testHistorySurvivesRestart() {
        let samples = [sample(27, 23, 55, 41), sample(28, 0, 5, 63)]
        XCTAssertTrue(HRVHistoryFiles(root: root).save(samples, account: "a", device: "w"))
        XCTAssertEqual(HRVHistoryFiles(root: root).load(account: "a", device: "w"), samples)
    }

    func testAccountsAndDevicesAreSeparate() {
        let files = HRVHistoryFiles(root: root)
        files.save([sample(28, 10, 0, 30)], account: "a", device: "w1")
        files.save([sample(28, 10, 0, 70)], account: "b", device: "w1")
        files.rememberDevice("w1", account: "a")
        XCTAssertEqual(files.load(account: "a", device: "w1").map(\.value), [30])
        XCTAssertEqual(files.load(account: "b", device: "w1").map(\.value), [70])
        XCTAssertEqual(files.load(account: "a", device: "w2"), [])
        XCTAssertEqual(files.load(account: "", device: "w1"), [])
        XCTAssertEqual(files.lastDevice(account: "a"), HRVHistoryFiles.name("w1"))
        XCTAssertNil(files.lastDevice(account: "b"))
        XCTAssertEqual(files.load(account: "a", deviceKey: HRVHistoryFiles.name("w1")).map(\.value), [30])
        files.remove(account: "a")
        XCTAssertEqual(files.load(account: "a", device: "w1"), [])
        XCTAssertEqual(files.load(account: "b", device: "w1").map(\.value), [70])
    }

    func testStats() {
        let stats = L.stats([sample(28, 2, 0, 80), sample(28, 7, 59, 60), sample(28, 8, 0, 40)], calendar: calendar)
        XCTAssertEqual(stats, L.Stats(average: 60, minimum: 40, maximum: 80, count: 3, dayAverage: 40, nightAverage: 70))
        XCTAssertNil(L.stats([sample(28, 12)], calendar: calendar)?.nightAverage)
    }

    func testDailyAggregationSkipsMissingDays() {
        let days = L.daily([sample(25, 9, 0, 40), sample(25, 10, 0, 60), sample(27, 9, 0, 70)], calendar: calendar)
        XCTAssertEqual(days, [
            L.DayAggregate(day: date(25, 0), average: 50, minimum: 40, maximum: 60, count: 2),
            L.DayAggregate(day: date(27, 0), average: 70, minimum: 70, maximum: 70, count: 1),
        ])
        let points = L.dailyPoints(days, calendar: calendar)
        XCTAssertEqual(points.map(\.segment), [0, 1])
    }

    func testMidnightSplitsDays() {
        let samples = [sample(27, 23, 55), sample(28, 0, 5)]
        let today = L.window(days: 1, endingOn: date(28), calendar: calendar)
        XCTAssertEqual(L.samples(samples, in: today), [samples[1]])
        XCTAssertEqual(L.samples(samples, in: L.shifted(today, by: -1, calendar: calendar)), [samples[0]])
        XCTAssertEqual(L.daily(samples, calendar: calendar).count, 2)
        XCTAssertEqual(L.recentPoints(samples).map(\.segment), [0, 0])
    }

    func testDayChartBreaksOnGaps() {
        let samples = [sample(28, 9, 0), sample(28, 9, 10), sample(28, 12, 0)]
        let points = L.points(samples, in: L.window(days: 1, endingOn: date(28), calendar: calendar), calendar: calendar)
        XCTAssertEqual(points.map(\.segment), [0, 0, 1])
        XCTAssertTrue(points.allSatisfy { $0.count == nil })
    }

    func testEmptyPeriods() {
        let window = L.window(days: 7, endingOn: date(28), calendar: calendar)
        XCTAssertNil(L.stats([], calendar: calendar))
        XCTAssertEqual(L.points([], in: window, calendar: calendar), [])
        XCTAssertEqual(L.recentPoints([]), [])
        XCTAssertEqual(L.periodSummary([], window: window, calendar: calendar), L.PeriodSummary(average: nil, days: [], changePercent: nil))
    }

    func testPeriodAverageAndChange() {
        let window = L.window(days: 7, endingOn: date(28), calendar: calendar)
        let previous = (15...17).map { sample($0, 12, 0, 50) }
        let current = [sample(26, 12, 0, 60), sample(26, 13, 0, 60), sample(27, 12, 0, 60), sample(28, 12, 0, 60)]
        let summary = L.periodSummary(previous + current, window: window, calendar: calendar)
        XCTAssertEqual(summary.average, 60)
        XCTAssertEqual(summary.changePercent ?? 0, 20, accuracy: 0.001)

        let thin = L.periodSummary([sample(15, 12, 0, 50)] + current, window: window, calendar: calendar)
        XCTAssertNil(thin.changePercent)
    }
}
#endif
