#if TAMYRFLOW_BETA
import Foundation

enum IndicatorMetric: String, CaseIterable, Identifiable {
    case pulse, oxygen, temperature, pressure, hrv, steps, sleep
    var id: String { rawValue }
}

struct IndicatorDayValue: Equatable, Identifiable {
    var date: Date
    var value: Double?
    var secondary: Double?
    var id: Date { date }
}

struct IndicatorPeriodSummary: Equatable {
    var average: Double?
    var averageSecondary: Double?
    var coveredDays: Int
    var periodDays: Int
}

struct IndicatorComparison: Equatable {
    var previousAverage: Double?
    var previousSecondary: Double?
    var delta: Double?
    var deltaSecondary: Double?
    var enoughData: Bool
}

enum IndicatorPresentationLogic {
    static func window(days: Int, endingOn end: Date, calendar: Calendar) -> (start: Date, end: Date) {
        let endDay = calendar.startOfDay(for: end)
        let start = calendar.date(byAdding: .day, value: -(days - 1), to: endDay) ?? endDay
        return (start, endDay)
    }

    static func previousWindow(days: Int, endingOn end: Date, calendar: Calendar) -> (start: Date, end: Date) {
        let current = window(days: days, endingOn: end, calendar: calendar)
        let previousEnd = calendar.date(byAdding: .day, value: -1, to: current.start) ?? current.start
        return window(days: days, endingOn: previousEnd, calendar: calendar)
    }

    static func shiftEnd(_ end: Date, days: Int, by direction: Int, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: direction * days, to: calendar.startOfDay(for: end)) ?? end
    }

    static func clampedEnd(_ end: Date, today: Date, calendar: Calendar) -> Date {
        min(calendar.startOfDay(for: end), calendar.startOfDay(for: today))
    }

    static func canMoveForward(end: Date, today: Date, calendar: Calendar) -> Bool {
        calendar.startOfDay(for: end) < calendar.startOfDay(for: today)
    }

    /// Missing days stay nil. A stored zero is kept only when `keepZero` is true.
    static func alignedDays(
        start: Date,
        end: Date,
        values: [Date: (Double, Double?)],
        keepZero: Bool,
        calendar: Calendar
    ) -> [IndicatorDayValue] {
        var days: [IndicatorDayValue] = []
        var day = calendar.startOfDay(for: start)
        let last = calendar.startOfDay(for: end)
        while day <= last {
            if let pair = values[day], keepZero || pair.0 > 0 {
                days.append(IndicatorDayValue(date: day, value: pair.0, secondary: pair.1))
            } else {
                days.append(IndicatorDayValue(date: day, value: nil, secondary: nil))
            }
            day = calendar.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        }
        return days
    }

    static func summary(_ days: [IndicatorDayValue], periodDays: Int) -> IndicatorPeriodSummary {
        let present = days.compactMap(\.value)
        let secondary = days.compactMap(\.secondary)
        return IndicatorPeriodSummary(
            average: mean(present),
            averageSecondary: mean(secondary),
            coveredDays: present.count,
            periodDays: periodDays
        )
    }

    /// Steps use the maximum stored total of the day. Summing cumulative readings would count the same steps twice.
    static func dailyStepTotals(_ samples: [(Date, Double)], calendar: Calendar) -> [Date: Double] {
        var totals: [Date: Double] = [:]
        for sample in samples {
            let day = calendar.startOfDay(for: sample.0)
            totals[day] = max(totals[day] ?? sample.1, sample.1)
        }
        return totals
    }

    static func comparison(
        current: IndicatorPeriodSummary,
        previous: IndicatorPeriodSummary,
        minimumCoverage: Int
    ) -> IndicatorComparison {
        let enough = current.coveredDays >= minimumCoverage && previous.coveredDays >= minimumCoverage
        guard enough, let now = current.average, let before = previous.average else {
            return IndicatorComparison(
                previousAverage: previous.average,
                previousSecondary: previous.averageSecondary,
                delta: nil,
                deltaSecondary: nil,
                enoughData: false
            )
        }
        return IndicatorComparison(
            previousAverage: before,
            previousSecondary: previous.averageSecondary,
            delta: now - before,
            deltaSecondary: zipDelta(current.averageSecondary, previous.averageSecondary),
            enoughData: true
        )
    }

    static func minimumCoverage(periodDays: Int, metric: IndicatorMetric) -> Int {
        if metric == .hrv { return min(periodDays, max(3, periodDays / 3)) }
        return min(periodDays, max(2, periodDays / 3))
    }

    /// Keeps first, last, minimum and maximum when a long series must be shortened.
    static func downsample(_ days: [IndicatorDayValue], limit: Int) -> [IndicatorDayValue] {
        guard days.count > limit, limit >= 4 else { return days }
        let present = days.enumerated().filter { $0.element.value != nil }
        guard let minItem = present.min(by: { ($0.element.value ?? 0) < ($1.element.value ?? 0) }),
              let maxItem = present.max(by: { ($0.element.value ?? 0) < ($1.element.value ?? 0) }) else {
            return days
        }
        var keep = Set([0, days.count - 1, minItem.offset, maxItem.offset])
        let step = Double(days.count - 1) / Double(limit - 1)
        for index in 0..<limit {
            keep.insert(Int((Double(index) * step).rounded()))
        }
        return keep.sorted().map { days[$0] }
    }

    static func nearestIndex(dates: [Date], to target: Date) -> Int? {
        guard !dates.isEmpty else { return nil }
        var best = 0
        var bestDelta = abs(dates[0].timeIntervalSince(target))
        for index in dates.indices.dropFirst() {
            let delta = abs(dates[index].timeIntervalSince(target))
            if delta < bestDelta {
                best = index
                bestDelta = delta
            }
        }
        return best
    }

    static func toggleExpanded(current: IndicatorMetric?, tapped: IndicatorMetric) -> IndicatorMetric? {
        current == tapped ? nil : tapped
    }

    static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    private static func zipDelta(_ current: Double?, _ previous: Double?) -> Double? {
        guard let current, let previous else { return nil }
        return current - previous
    }
}
#endif
