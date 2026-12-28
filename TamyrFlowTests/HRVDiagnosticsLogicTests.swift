import XCTest

final class HRVDiagnosticsLogicTests: XCTestCase {
    private typealias L = HRVDiagnosticsLogic
    private let calendar = HRVDiagnosticsLogic.calendar(timeZone: TimeZone(secondsFromGMT: 5 * 3600)!)

    private var now: Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 16))!
    }

    private func row(_ time: Any = "01:05", _ value: Any = "42", extra: [String: Any] = [:]) -> [String: Any] {
        var result: [String: Any] = ["time": time, "hrvValue": value]
        result.merge(extra) { $1 }
        return result
    }

    private func summary(_ days: [[[String: Any]]]) -> L.Summary {
        L.summarize(days.enumerated().map { (start: L.dayStart(offset: $0.offset, now: now, calendar: calendar), rows: $0.element) }, now: now, calendar: calendar)
    }

    func testStringAndNumericValues() {
        XCTAssertEqual(L.value("42"), .valid(42))
        XCTAssertEqual(L.value(" 42 "), .valid(42))
        XCTAssertEqual(L.value(NSNumber(value: 42)), .valid(42))
        XCTAssertEqual(L.value("1"), .valid(1))
        XCTAssertEqual(L.value("210"), .valid(210))
    }

    func testInvalidValuesAreSeparated() {
        XCTAssertEqual(L.value("0"), .zero)
        XCTAssertEqual(L.value("255"), .invalid255)
        XCTAssertEqual(L.value("211"), .outOfRange)
        XCTAssertEqual(L.value("-3"), .outOfRange)
        XCTAssertEqual(L.value(""), .unreadable)
        XCTAssertEqual(L.value("abc"), .unreadable)
        XCTAssertEqual(L.value("nan"), .unreadable)
        XCTAssertEqual(L.value(NSNull()), .unreadable)
        XCTAssertEqual(L.value(nil), .unreadable)

        let s = summary([[row("01:00", "0"), row("01:01", "255"), row("01:02", "300"), row("01:03", NSNull())]])
        XCTAssertEqual([s.zero, s.invalid255, s.outOfRange, s.unreadable], [1, 1, 1, 1])
        XCTAssertEqual(s.days, [L.Day(start: L.dayStart(offset: 0, now: now, calendar: calendar), rows: 4, valid: 0)])
        XCTAssertNil(s.last)
        XCTAssertNil(s.average)
    }

    func testTimestamps() {
        let day = L.dayStart(offset: 0, now: now, calendar: calendar)
        let date = L.date("07:30", dayStart: day, calendar: calendar)
        XCTAssertEqual(date.map { L.stamp($0.date, calendar: calendar) }, "2026-12-28T07:30")
        XCTAssertEqual(date?.hour, 7)
        XCTAssertNotNil(L.date("07:30:15", dayStart: day, calendar: calendar))
        for bad: Any in ["", "7", "24:00", "12:60", "12:00:60", "aa:bb", "-1:00", "12:", "1:2:3:4", NSNull(), 730] {
            XCTAssertNil(L.date(bad, dayStart: day, calendar: calendar), "\(bad)")
        }
        XCTAssertNil(L.date(nil, dayStart: day, calendar: calendar))
    }

    func testFutureAndBrokenTimestampsAreCounted() {
        let s = summary([[row("23:00"), row("bad"), row(NSNull())]])
        XCTAssertEqual(s.invalidTimestamp, 3)
        XCTAssertTrue(s.records.isEmpty)
    }

    func testTimeZoneDecidesTheDay() {
        let utc = L.calendar(timeZone: TimeZone(secondsFromGMT: 0)!)
        let instant = calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: 2))!
        XCTAssertEqual(L.dayKey(L.dayStart(offset: 0, now: instant, calendar: calendar), calendar: calendar), "2026-12-28")
        XCTAssertEqual(L.dayKey(L.dayStart(offset: 0, now: instant, calendar: utc), calendar: utc), "2026-12-27")
    }

    func testMidnightCrossingKeepsOrderAndInterval() {
        let s = summary([
            [row("00:00"), row("00:05"), row("00:10")],
            [row("23:45"), row("23:50"), row("23:55")],
        ])
        XCTAssertEqual(s.first.map { L.stamp($0.date, calendar: calendar) }, "2026-12-27T23:45")
        XCTAssertEqual(s.last.map { L.stamp($0.date, calendar: calendar) }, "2026-12-28T00:10")
        XCTAssertEqual(s.usualInterval, 5)
        XCTAssertEqual(s.dayCount, 3)
        XCTAssertEqual(s.nightCount, 3)
        XCTAssertEqual(s.hours, [0, 23])
    }

    func testDuplicatesAreDropped() {
        let s = summary([[row("01:00", "40"), row("01:00", "40"), row("01:01", "60")]])
        XCTAssertEqual(s.duplicates, 1)
        XCTAssertEqual(s.days.first?.rows, 3)
        XCTAssertEqual(s.days.first?.valid, 2)
        XCTAssertEqual(s.minimum, 40)
        XCTAssertEqual(s.maximum, 60)
        XCTAssertEqual(s.average, 50)
    }

    func testMetadata() {
        let s = summary([[
            row(extra: ["testType": "0", "protocolType": NSNumber(value: 1), "hearts": ["80", "82"] as [Any]]),
            row("01:01", extra: ["testType": NSNull(), "hearts": ["0", ""] as [Any], "secret": "x"]),
            row("01:02", extra: ["testType": "1", "hearts": NSNull()]),
        ]])
        XCTAssertEqual(s.protocolTypes, [1])
        XCTAssertEqual(s.testTypes, ["0": 1, "1": 1, "unknown": 1])
        XCTAssertEqual(s.rowsWithRR, 1)
        XCTAssertEqual(s.otherKeys, 1)
        XCTAssertFalse(s.keys.contains("secret"))
    }

    func testDayCount() {
        XCTAssertEqual(L.dayCount(saveDays: nil), 3)
        XCTAssertEqual(L.dayCount(saveDays: 0), 3)
        XCTAssertEqual(L.dayCount(saveDays: 3), 3)
        XCTAssertEqual(L.dayCount(saveDays: 30), 7)
    }

    func testStressPresence() {
        let absent = L.summarizeStress([[["heartValue": "70"], ["stress": NSNull()]]])
        XCTAssertEqual(absent.rows, 0)
        XCTAssertEqual(L.stressReason(stressType: 0, summary: absent), "stress_type_unsupported")
        XCTAssertEqual(L.stressReason(stressType: nil, summary: absent), "key_absent_capability_unknown")
        XCTAssertEqual(L.stressReason(stressType: 2, summary: absent), "key_absent")
        XCTAssertEqual(L.stressReason(stressType: 0, summary: L.summarizeStress([[]])), "no_daily_blocks")
        XCTAssertEqual(L.stressReason(stressType: 0, summary: nil), "database_not_read")

        let present = L.summarizeStress([[["stress": "35"], ["stress": "0"], ["stress": ""], ["stress": 140]]])
        XCTAssertEqual(present.rowsByDay, [4])
        XCTAssertEqual(present.nonZero, 2)
        XCTAssertEqual(present.unreadable, 1)
        XCTAssertEqual(present.outOfRange, 1)
        XCTAssertEqual(L.stressReason(stressType: 2, summary: present), "records_found")
    }

    func testUnknownCapabilitiesStayUnknown() {
        XCTAssertNil(L.hrvSupported(nil))
        XCTAssertNil(L.stressSupported(nil))
        XCTAssertEqual(L.stressSupported(1), false)
        XCTAssertEqual(L.stressSupported(2), true)
        XCTAssertEqual(L.hrvWindow(nil), "unknown")
        XCTAssertEqual(L.hrvWindow(1), "00:00-08:00")
        XCTAssertEqual(L.hrvWindow(3), "00:00-24:00")
        XCTAssertNil(L.fatigueFlag(nil))
        XCTAssertEqual(L.fatigueFlag(Data([0, 0, 0, 0, 0, 0, 0, 1])), 1)

        let report = HRVDiagnosticsSnapshot(source: .noDevice, readAt: now).reportLines(calendar: calendar).joined(separator: " ")
        XCTAssertTrue(report.contains("hrvType=unknown "))
        XCTAssertTrue(report.contains("stressSwitch(29)=unknown"))
        XCTAssertTrue(report.contains("rowsByDay=unknown"))
        XCTAssertTrue(report.contains("keyPresent=unknown"))
        XCTAssertTrue(report.contains("supported=unknown"))
    }

    func testReportHasNoMeasuredValues() {
        let hrv = summary([[row("01:00", "137", extra: ["hearts": ["91", "93"] as [Any]])]])
        let stress = L.summarizeStress([[["stress": "77"]]])
        var caps = HRVDiagnosticsSnapshot.Capabilities()
        caps.hrvType = 1
        caps.hrvSwitch = .enabled
        let report = HRVDiagnosticsSnapshot(source: .connected, capabilities: caps, hrv: hrv, stress: stress, readAt: now)
            .reportLines(calendar: calendar)
        let text = report.joined(separator: "\n")
        for value in ["137", "91", "93", "77"] {
            XCTAssertFalse(text.contains(value), value)
        }
        XCTAssertEqual(report.first, "hrvStress:")
        let fields = Set(report.flatMap { $0.split(separator: " ").map(String.init) })
        XCTAssertTrue(fields.contains("hrvSwitch(13)=enabled"))
        XCTAssertTrue(fields.contains("rowsByDay=1"))
        XCTAssertTrue(fields.contains("keys=hearts/hrvValue/time"))
        XCTAssertTrue(fields.contains("keyPresent=yes"))
        XCTAssertTrue(fields.contains("nonZero=1"))
    }
}
