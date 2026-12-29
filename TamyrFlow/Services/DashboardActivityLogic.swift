#if TAMYRFLOW_BETA
import Foundation

struct DashboardRecentSample: Equatable {
    var metric: String
    var value: Double
    var secondary: Double?
    var recordedAt: Date
}

enum DashboardActivityPeriod: String, CaseIterable, Identifiable {
    case day, week, month
    var id: String { rawValue }
}

struct DashboardStepBar: Equatable, Identifiable {
    var id: String
    var start: Date
    var end: Date
    /// Nil means the source has no record. Zero is a confirmed empty interval.
    var steps: Double?
    var selectable: Bool
}

struct DashboardStepSample: Equatable {
    var date: Date
    var value: Double
}

struct DashboardStepBlock: Equatable {
    var date: Date
    /// Interval steps for this block. Nil means the block has no step reading.
    var steps: Double?
}

struct SleepMiniSegment: Equatable {
    var start: Date
    var end: Date
    var stage: Int
}

struct SleepMiniFrame: Equatable {
    var x: Double
    var width: Double
    var stage: Int
}

enum DashboardActivityLogic {
    static func startOfDay(_ date: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: date)
    }

    static func weekDays(endingOn end: Date, calendar: Calendar) -> [Date] {
        let endDay = calendar.startOfDay(for: end)
        return (0..<7).compactMap { offset in
            calendar.date(byAdding: .day, value: offset - 6, to: endDay)
        }
    }

    static func monthDays(containing date: Date, calendar: Calendar) -> [Date] {
        let start = calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? calendar.startOfDay(for: date)
        let count = calendar.range(of: .day, in: .month, for: start)?.count ?? 30
        return (0..<count).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    static func shift(_ end: Date, period: DashboardActivityPeriod, by direction: Int, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: end)
        switch period {
        case .day:
            return calendar.date(byAdding: .day, value: direction, to: day) ?? day
        case .week:
            return calendar.date(byAdding: .day, value: direction * 7, to: day) ?? day
        case .month:
            let month = calendar.date(from: calendar.dateComponents([.year, .month], from: day)) ?? day
            guard let next = calendar.date(byAdding: .month, value: direction, to: month) else { return day }
            let days = calendar.range(of: .day, in: .month, for: next)?.count ?? 28
            return calendar.date(byAdding: .day, value: days - 1, to: next) ?? next
        }
    }

    static func canMoveForward(end: Date, today: Date, calendar: Calendar) -> Bool {
        calendar.startOfDay(for: end) < calendar.startOfDay(for: today)
    }

    static func clampedEnd(_ end: Date, today: Date, calendar: Calendar) -> Date {
        min(calendar.startOfDay(for: end), calendar.startOfDay(for: today))
    }

    /// Daily totals keyed by start of day. A missing key stays missing. Zero is kept only when the source stored zero.
    static func dayBars(
        days: [Date],
        totals: [Date: Double],
        today: Date,
        calendar: Calendar
    ) -> [DashboardStepBar] {
        let todayStart = calendar.startOfDay(for: today)
        return days.map { day in
            let start = calendar.startOfDay(for: day)
            let end = calendar.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
            let future = start > todayStart
            return DashboardStepBar(
                id: dayKey(start, calendar: calendar),
                start: start,
                end: end,
                steps: future ? nil : totals[start],
                selectable: !future
            )
        }
    }

    /// Hourly bars only from monotonic cumulative totals. A counter reset starts a new run and is not added twice.
    static func hourBars(samples: [DashboardStepSample], day: Date, today: Date, now: Date, calendar: Calendar) -> [DashboardStepBar] {
        let start = calendar.startOfDay(for: day)
        let ordered = samples.filter { calendar.isDate($0.date, inSameDayAs: start) }.sorted { $0.date < $1.date }
        guard ordered.count >= 2 else { return [] }
        var buckets = Array(repeating: Optional<Double>.none, count: 24)
        var previous = ordered[0].value
        var sawIncrease = false
        for sample in ordered.dropFirst() {
            if sample.value < previous {
                previous = sample.value
                continue
            }
            let delta = sample.value - previous
            previous = sample.value
            guard delta > 0 else { continue }
            sawIncrease = true
            let hour = calendar.component(.hour, from: sample.date)
            buckets[hour] = (buckets[hour] ?? 0) + delta
        }
        guard sawIncrease else { return [] }
        let isToday = calendar.isDate(start, inSameDayAs: today)
        let currentHour = calendar.component(.hour, from: now)
        return (0..<24).map { hour in
            let hourStart = calendar.date(byAdding: .hour, value: hour, to: start) ?? start
            let hourEnd = calendar.date(byAdding: .hour, value: 1, to: hourStart) ?? hourStart
            let future = isToday && hour > currentHour
            return DashboardStepBar(
                id: "hour-\(hour)",
                start: hourStart,
                end: hourEnd,
                steps: future ? nil : buckets[hour],
                selectable: !future
            )
        }
    }

    static func defaultSelection(bars: [DashboardStepBar], today: Date, calendar: Calendar) -> String? {
        if let todayBar = bars.last(where: { $0.selectable && calendar.isDate($0.start, inSameDayAs: today) }) {
            return todayBar.id
        }
        return bars.last(where: { $0.selectable && ($0.steps ?? 0) > 0 })?.id
            ?? bars.last(where: \.selectable)?.id
    }

    /// Picks the bar whose horizontal category contains x. Future bars are skipped.
    static func barIndex(at x: Double, width: Double, bars: [DashboardStepBar]) -> Int? {
        guard width > 0, !bars.isEmpty else { return nil }
        let clamped = min(max(x, 0), width - 0.001)
        let raw = Int((clamped / width) * Double(bars.count))
        let index = min(max(raw, 0), bars.count - 1)
        if bars[index].selectable { return index }
        return bars[..<index].lastIndex(where: \.selectable)
    }

    static func periodTotal(_ bars: [DashboardStepBar]) -> Double? {
        let values = bars.compactMap(\.steps)
        guard !values.isEmpty else { return nil }
        return values.reduce(0, +)
    }

    static func goalPercent(steps: Int, goal: Double?) -> String? {
        guard let goal, goal > 0 else { return nil }
        let ratio = Double(steps) / goal
        if ratio > 0, ratio < 0.005 { return "<1%" }
        return "\(Int((ratio * 100).rounded()))%"
    }

    static func goalFill(steps: Int, goal: Double?) -> Double {
        guard let goal, goal > 0 else { return 0 }
        return min(1, max(0, Double(steps) / goal))
    }

    static func stepWord(count: Int, language: String, one: String, few: String, many: String) -> String {
        let n = abs(count)
        if language.hasPrefix("ru") {
            let mod10 = n % 10
            let mod100 = n % 100
            if mod10 == 1, mod100 != 11 { return one }
            if (2...4).contains(mod10), !(12...14).contains(mod100) { return few }
            return many
        }
        if language.hasPrefix("en") { return n == 1 ? one : many }
        return many
    }

    /// Groups interval step blocks by hour. Repeated timestamps keep the first reading.
    static func hourBarsFromIntervals(
        _ blocks: [DashboardStepBlock],
        day: Date,
        today: Date,
        now: Date,
        calendar: Calendar
    ) -> [DashboardStepBar] {
        let start = calendar.startOfDay(for: day)
        var seen = Set<TimeInterval>()
        var buckets = Array(repeating: 0.0, count: 24)
        var found = false
        for block in blocks.sorted(by: { $0.date < $1.date }) {
            guard calendar.isDate(block.date, inSameDayAs: start), let steps = block.steps, steps >= 0 else { continue }
            let stamp = block.date.timeIntervalSince1970
            guard seen.insert(stamp).inserted else { continue }
            found = true
            let hour = calendar.component(.hour, from: block.date)
            buckets[hour] += steps
        }
        guard found, buckets.contains(where: { $0 > 0 }) else { return [] }
        let isToday = calendar.isDate(start, inSameDayAs: today)
        let currentHour = calendar.component(.hour, from: now)
        return (0..<24).map { hour in
            let hourStart = calendar.date(byAdding: .hour, value: hour, to: start) ?? start
            let hourEnd = calendar.date(byAdding: .hour, value: 1, to: hourStart) ?? hourStart
            let future = isToday && hour > currentHour
            return DashboardStepBar(
                id: "hour-\(hour)",
                start: hourStart,
                end: hourEnd,
                steps: future ? nil : buckets[hour],
                selectable: !future
            )
        }
    }

    static func mergedSleep(_ spans: [SleepMiniSegment]) -> [SleepMiniSegment] {
        var result: [SleepMiniSegment] = []
        for span in spans.sorted(by: { $0.start < $1.start }) where span.end > span.start {
            if var last = result.last, last.stage == span.stage, span.start.timeIntervalSince(last.end) <= 1 {
                last.end = max(last.end, span.end)
                result[result.count - 1] = last
            } else {
                result.append(span)
            }
        }
        return result
    }

    /// Places every sleep segment inside `width`. Time proportions are preserved and nothing is laid out past the edges.
    static func sleepFrames(_ spans: [SleepMiniSegment], width: Double) -> [SleepMiniFrame] {
        let merged = mergedSleep(spans)
        guard let start = merged.first?.start, let end = merged.map(\.end).max(), width > 0 else { return [] }
        let duration = max(end.timeIntervalSince(start), 1)
        return merged.map { span in
            let x = width * span.start.timeIntervalSince(start) / duration
            let endX = width * span.end.timeIntervalSince(start) / duration
            let clampedX = min(max(x, 0), width)
            let clampedEnd = min(max(endX, clampedX), width)
            return SleepMiniFrame(x: clampedX, width: max(0, clampedEnd - clampedX), stage: span.stage)
        }
    }

    static func oxygenParts(_ value: Double?) -> (number: String, unit: String) {
        guard let value else { return ("—", "%") }
        return ("\(Int(value.rounded()))", "%")
    }

    static func sparkline(_ values: [Double], limit: Int = 24) -> [Double] {
        Array(values.suffix(limit))
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
#endif
