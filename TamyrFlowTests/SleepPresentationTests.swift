import XCTest

final class SleepPresentationTests: XCTestCase {
    private var calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 5 * 3600)!
        return calendar
    }()

    private func time(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    private var night: SleepSession {
        let start = time(27, 23, 25)
        let plan = [(1, 40), (0, 120), (1, 90), (0, 110), (1, 80), (0, 80), (1, 90)]
        let stages: [Int?] = plan.flatMap { Array(repeating: $0.0, count: $0.1) }
        return SleepSession(
            id: "night", start: start, end: time(28, 9, 35), totalMinutes: 610,
            deepMinutes: 310, lightMinutes: 300, remMinutes: 0, awakeMinutes: 0, awakenings: 0,
            spans: SleepPresentation.spans(stages: stages, start: start, pointSeconds: 60)
        )
    }

    func testDurationFormat() {
        let ru = DurationFormatter(hours: "%d ч", minutes: "%d мин", hoursAndMinutes: "%d ч %d мин")
        let cases = [(610, "10 ч 10 мин"), (310, "5 ч 10 мин"), (300, "5 ч"), (90, "1 ч 30 мин"),
                     (60, "1 ч"), (45, "45 мин"), (0, "0 мин"), (-5, "0 мин")]
        for (minutes, text) in cases { XCTAssertEqual(ru.string(minutes), text) }
        let en = DurationFormatter(hours: "%d h", minutes: "%d min", hoursAndMinutes: "%d h %d min")
        XCTAssertEqual(en.string(610), "10 h 10 min")
    }

    func testSharesUseSleepTimeAndLeaveAwakeOut() {
        var session = night
        session.awakeMinutes = 61
        let shares = SleepPresentation.shares(session)
        XCTAssertEqual(shares.map(\.stage), [.deep, .light, .rem, .awake])
        XCTAssertEqual(shares.map(\.percent), [51, 49, 0, nil])
        XCTAssertEqual(shares[0].fraction, 310.0 / 610.0, accuracy: 0.0001)
        XCTAssertEqual(shares[3].fraction, 0.1, accuracy: 0.0001)
    }

    func testMissingStagesStayMissing() {
        var session = night
        session.remMinutes = nil
        session.awakeMinutes = -1
        let shares = SleepPresentation.shares(session)
        XCTAssertNil(shares[2].minutes)
        XCTAssertNil(shares[2].percent)
        XCTAssertNil(shares[3].minutes)

        let blank = SleepSession(id: "blank", totalMinutes: 400, deepMinutes: 0, lightMinutes: 0, remMinutes: 0)
        XCTAssertEqual(SleepPresentation.shares(blank).map(\.minutes), [nil, nil, nil, nil])
        XCTAssertNil(SleepTimeline(blank, calendar: calendar))
    }

    func testZeroDuration() {
        let empty = SleepSession(id: "empty", totalMinutes: 0, deepMinutes: 0, lightMinutes: 0, remMinutes: 0, awakeMinutes: 0)
        XCTAssertFalse(empty.hasData)
        XCTAssertTrue(SleepPresentation.ordered([empty]).isEmpty)
        for share in SleepPresentation.shares(empty) {
            XCTAssertNil(share.percent)
            XCTAssertEqual(share.fraction, 0)
        }
        XCTAssertTrue(SleepPresentation.spans(stages: [], start: time(27, 23), pointSeconds: 60).isEmpty)
    }

    func testCrossingMidnight() throws {
        let fixed = SleepPresentation.interval(start: time(28, 23, 25), end: time(28, 9, 35), calendar: calendar)
        XCTAssertEqual(fixed.start, time(27, 23, 25))
        XCTAssertEqual(fixed.end, time(28, 9, 35))
        let kept = SleepPresentation.interval(start: time(27, 23, 25), end: time(28, 9, 35), calendar: calendar)
        XCTAssertEqual(kept.start, time(27, 23, 25))

        let timeline = try XCTUnwrap(SleepTimeline(night, calendar: calendar))
        XCTAssertEqual(timeline.start, time(27, 23, 25))
        XCTAssertEqual(timeline.end, time(28, 9, 35))
        XCTAssertEqual(timeline.hours, (0...9).map { time(28, $0) })
        XCTAssertEqual(timeline.position(of: time(28, 0)), 35.0 / 610.0, accuracy: 0.0001)
    }

    func testSpansKeepTheirRealBounds() throws {
        let timeline = try XCTUnwrap(SleepTimeline(night, calendar: calendar))
        XCTAssertEqual(timeline.spans.count, 7)
        XCTAssertEqual(timeline.spans[1].stage, .deep)
        XCTAssertEqual(timeline.spans[1].start, time(28, 0, 5))
        XCTAssertEqual(timeline.spans[1].minutes, 120)
        XCTAssertEqual(timeline.spans.last?.end, time(28, 9, 35))
        XCTAssertFalse(timeline.spans.contains { $0.stage == .rem })

        let frame = timeline.frame(of: timeline.spans[1], width: 610)
        XCTAssertEqual(frame.x, 40, accuracy: 0.0001)
        XCTAssertEqual(frame.width, 120, accuracy: 0.0001)
        XCTAssertEqual(timeline.span(at: 100.0 / 610.0), timeline.spans[1])
        XCTAssertEqual(timeline.span(at: 1), timeline.spans.last)
    }

    func testUnknownPointsAreGaps() throws {
        let start = time(28, 1)
        let spans = SleepPresentation.spans(stages: [0, 0, nil, 7, 1], start: start, pointSeconds: 60)
        XCTAssertEqual(spans.map(\.stage), [.deep, .light])
        XCTAssertEqual(spans[1].start, time(28, 1, 4))
        let session = SleepSession(id: "gap", start: start, end: time(28, 1, 5), totalMinutes: 3, spans: spans)
        let timeline = try XCTUnwrap(SleepTimeline(session, calendar: calendar))
        XCTAssertNil(timeline.span(at: timeline.position(of: time(28, 1, 3))))
    }

    func testShortSleepStillHasHourMarks() throws {
        let start = time(28, 14, 10)
        let session = SleepSession(
            id: "nap", start: start, end: time(28, 14, 40), totalMinutes: 30,
            spans: SleepPresentation.spans(stages: Array(repeating: 1, count: 30), start: start, pointSeconds: 60)
        )
        let timeline = try XCTUnwrap(SleepTimeline(session, calendar: calendar))
        XCTAssertEqual(timeline.hours, [time(28, 14), time(28, 15)])
        XCTAssertEqual(timeline.spans[0].start, start)
    }

    func testHourLabelsDoNotOverlap() throws {
        let timeline = try XCTUnwrap(SleepTimeline(night, calendar: calendar))
        for width in [240.0, 320.0, 400.0, 900.0] {
            let labels = timeline.labels(width: width, labelWidth: 32, calendar: calendar)
            XCTAssertFalse(labels.isEmpty)
            XCTAssertGreaterThanOrEqual(labels[0].center, 16)
            XCTAssertLessThanOrEqual(labels[labels.count - 1].center, width - 16)
            for (left, right) in zip(labels, labels.dropFirst()) {
                XCTAssertGreaterThanOrEqual(right.center - left.center, 40)
            }
        }
        XCTAssertEqual(timeline.labels(width: 900, labelWidth: 32, calendar: calendar).count, 10)
    }

    func testDaysStopAtToday() {
        let now = time(28, 10, 30)
        XCTAssertEqual(SleepPresentation.day(now, offset: 1, now: now, calendar: calendar), time(28, 0))
        XCTAssertEqual(SleepPresentation.day(now, offset: -1, now: now, calendar: calendar), time(27, 0))
    }
}
