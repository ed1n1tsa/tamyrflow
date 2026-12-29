#if TAMYRFLOW_BETA
import Foundation

/// Presentation rules for the Beta metric detail screens.
/// Stored measurements are not changed here.
enum MetricDetailKind: String, Equatable {
    case pulse, spo2, temperature, bloodPressure, hrv, steps
}

struct MetricSample: Equatable, Identifiable {
    var id: String
    var date: Date
    var value: Double
    /// Diastolic pressure. Nil for every other metric.
    var secondary: Double?
}

struct MetricPlotPoint: Equatable, Identifiable {
    var id: String
    var date: Date
    var value: Double
    var secondary: Double?
    /// False starts a new line. Gaps are not filled.
    var connected: Bool
    var isAggregate: Bool
}

struct MetricAxis: Equatable {
    var minimum: Double
    var maximum: Double
    var ticks: [Double]
}

struct MetricPeriodStats: Equatable {
    var minimum: Double?
    var average: Double?
    var maximum: Double?
    var minimumSecondary: Double?
    var averageSecondary: Double?
    var maximumSecondary: Double?
    var count: Int
}

enum MetricDetailLogic {
    static let dayGap: TimeInterval = 45 * 60

    // MARK: - Window

    static func dayCount(_ period: PulsePeriod) -> Int { period.dayCount }

    static func window(period: PulsePeriod, endingOn end: Date, calendar: Calendar) -> (start: Date, endExclusive: Date) {
        let endDay = calendar.startOfDay(for: end)
        let start = calendar.date(byAdding: .day, value: -(period.dayCount - 1), to: endDay) ?? endDay
        let endExclusive = calendar.date(byAdding: .day, value: 1, to: endDay) ?? endDay.addingTimeInterval(86_400)
        return (start, endExclusive)
    }

    static func shift(_ end: Date, period: PulsePeriod, by direction: Int, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: end)
        return calendar.date(byAdding: .day, value: direction * period.dayCount, to: day) ?? day
    }

    static func canMoveForward(end: Date, today: Date, calendar: Calendar) -> Bool {
        calendar.startOfDay(for: end) < calendar.startOfDay(for: today)
    }

    static func clampedEnd(_ end: Date, today: Date, calendar: Calendar) -> Date {
        let day = calendar.startOfDay(for: end)
        let now = calendar.startOfDay(for: today)
        return min(day, now)
    }

    // MARK: - Samples

    static func inWindow(_ samples: [MetricSample], start: Date, endExclusive: Date) -> [MetricSample] {
        samples.filter { $0.date >= start && $0.date < endExclusive }.sorted { $0.date < $1.date }
    }

    /// Day chart keeps each real measurement. Week and month use one point per day that has data.
    static func plotPoints(_ samples: [MetricSample], kind: MetricDetailKind, period: PulsePeriod, calendar: Calendar) -> [MetricPlotPoint] {
        let ordered = samples.sorted { $0.date < $1.date }
        guard !ordered.isEmpty else { return [] }
        if period == .day {
            if kind == .steps { return stepDayPoints(ordered, calendar: calendar) }
            return connected(ordered.map {
                MetricPlotPoint(id: $0.id, date: $0.date, value: $0.value, secondary: $0.secondary, connected: false, isAggregate: false)
            }, gap: dayGap)
        }
        return dailyPoints(ordered, kind: kind, calendar: calendar)
    }

    static func dailyPoints(_ samples: [MetricSample], kind: MetricDetailKind, calendar: Calendar) -> [MetricPlotPoint] {
        var buckets: [Date: [MetricSample]] = [:]
        for sample in samples {
            buckets[calendar.startOfDay(for: sample.date), default: []].append(sample)
        }
        let days = buckets.keys.sorted()
        var points: [MetricPlotPoint] = []
        var previous: Date?
        for day in days {
            guard let rows = buckets[day], !rows.isEmpty else { continue }
            let value: Double
            let secondary: Double?
            if kind == .steps {
                value = rows.map(\.value).max() ?? 0
                secondary = nil
            } else if kind == .bloodPressure {
                value = mean(rows.map(\.value)) ?? 0
                secondary = mean(rows.compactMap(\.secondary))
            } else {
                value = mean(rows.map(\.value)) ?? 0
                secondary = nil
            }
            let connected: Bool
            if let previous {
                connected = (calendar.dateComponents([.day], from: previous, to: day).day ?? 99) == 1
            } else {
                connected = false
            }
            points.append(MetricPlotPoint(id: dayKey(day, calendar: calendar), date: day, value: value, secondary: secondary, connected: connected, isAggregate: true))
            previous = day
        }
        return points
    }

    /// Hourly bars only when the day has monotonic cumulative totals. Otherwise one real daily total.
    static func stepDayPoints(_ samples: [MetricSample], calendar: Calendar) -> [MetricPlotPoint] {
        let ordered = samples.sorted { $0.date < $1.date }
        guard let total = ordered.map(\.value).max() else { return [] }
        let deltas = hourlyStepDeltas(ordered, calendar: calendar)
        if deltas.isEmpty {
            let stamp = ordered.last?.date ?? calendar.startOfDay(for: Date())
            return [MetricPlotPoint(id: "steps-day", date: stamp, value: total, secondary: nil, connected: false, isAggregate: true)]
        }
        return deltas.map {
            MetricPlotPoint(id: "steps-\($0.hour)", date: $0.date, value: $0.steps, secondary: nil, connected: false, isAggregate: true)
        }
    }

    static func hourlyStepDeltas(_ samples: [MetricSample], calendar: Calendar) -> [(hour: Int, date: Date, steps: Double)] {
        guard samples.count >= 2 else { return [] }
        var previous = samples[0].value
        var buckets: [Int: Double] = [:]
        for sample in samples.dropFirst() {
            guard sample.value >= previous else { return [] }
            let delta = sample.value - previous
            previous = sample.value
            guard delta > 0 else { continue }
            let hour = calendar.component(.hour, from: sample.date)
            buckets[hour, default: 0] += delta
        }
        return buckets.keys.sorted().compactMap { hour in
            guard let steps = buckets[hour], steps > 0 else { return nil }
            let day = calendar.startOfDay(for: samples[0].date)
            let date = calendar.date(byAdding: .hour, value: hour, to: day) ?? day
            return (hour, date, steps)
        }
    }

    static func connected(_ points: [MetricPlotPoint], gap: TimeInterval) -> [MetricPlotPoint] {
        var result = points
        for index in result.indices {
            if index == 0 {
                result[index].connected = false
            } else {
                result[index].connected = result[index].date.timeIntervalSince(result[index - 1].date) <= gap
            }
        }
        return result
    }

    // MARK: - Selection

    /// Nearest real point by time. Ties keep the earlier point.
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

    static func date(at fraction: Double, start: Date, end: Date) -> Date {
        let clamped = min(1, max(0, fraction))
        return start.addingTimeInterval(end.timeIntervalSince(start) * clamped)
    }

    static func fraction(of date: Date, start: Date, end: Date) -> Double {
        let span = end.timeIntervalSince(start)
        guard span > 0 else { return 0 }
        return min(1, max(0, date.timeIntervalSince(start) / span))
    }

    // MARK: - Axis

    static func axis(kind: MetricDetailKind, values: [Double], secondary: [Double] = []) -> MetricAxis {
        let all = (values + secondary).filter(\.isFinite)
        guard let dataMin = all.min(), let dataMax = all.max() else {
            return fallbackAxis(kind)
        }
        switch kind {
        case .spo2:
            let top = 100.0
            var bottom = min(94, floor(dataMin))
            if dataMin >= 94 { bottom = 94 }
            if bottom >= top { bottom = top - 4 }
            let ticks = spo2Ticks(bottom: bottom, top: top)
            return MetricAxis(minimum: bottom, maximum: top, ticks: ticks)
        case .temperature:
            return paddedAxis(dataMin: dataMin, dataMax: dataMax, step: 0.5, minimumSpan: 1.5)
        case .pulse:
            return paddedAxis(dataMin: dataMin, dataMax: dataMax, step: 20, minimumSpan: 40)
        case .bloodPressure:
            return paddedAxis(dataMin: dataMin, dataMax: dataMax, step: 20, minimumSpan: 40)
        case .hrv:
            return paddedAxis(dataMin: dataMin, dataMax: dataMax, step: 10, minimumSpan: 20)
        case .steps:
            let top = max(dataMax, 1)
            let axis = paddedAxis(dataMin: 0, dataMax: top, step: niceStep(top), minimumSpan: niceStep(top))
            return MetricAxis(minimum: 0, maximum: axis.maximum, ticks: axis.ticks.filter { $0 >= 0 })
        }
    }

    static func fallbackAxis(_ kind: MetricDetailKind) -> MetricAxis {
        switch kind {
        case .spo2: return MetricAxis(minimum: 94, maximum: 100, ticks: [94, 96, 98, 100])
        case .temperature: return MetricAxis(minimum: 35.5, maximum: 37.5, ticks: [35.5, 36, 36.5, 37, 37.5])
        case .pulse: return MetricAxis(minimum: 40, maximum: 120, ticks: [40, 60, 80, 100, 120])
        case .bloodPressure: return MetricAxis(minimum: 60, maximum: 140, ticks: [60, 80, 100, 120, 140])
        case .hrv: return MetricAxis(minimum: 20, maximum: 80, ticks: [20, 40, 60, 80])
        case .steps: return MetricAxis(minimum: 0, maximum: 1000, ticks: [0, 500, 1000])
        }
    }

    static func paddedAxis(dataMin: Double, dataMax: Double, step: Double, minimumSpan: Double) -> MetricAxis {
        var low = dataMin
        var high = dataMax
        if high - low < minimumSpan {
            let mid = (high + low) / 2
            low = mid - minimumSpan / 2
            high = mid + minimumSpan / 2
        }
        let pad = max(step * 0.25, (high - low) * 0.08)
        low -= pad
        high += pad
        let start = floor(low / step) * step
        let end = ceil(high / step) * step
        var ticks: [Double] = []
        var tick = start
        while tick <= end + step * 0.01 {
            ticks.append((tick * 1000).rounded() / 1000)
            tick += step
        }
        if ticks.count > 6 {
            let strideBy = Int(ceil(Double(ticks.count) / 5))
            ticks = ticks.enumerated().compactMap { $0.offset % strideBy == 0 || $0.offset == ticks.count - 1 ? $0.element : nil }
        }
        return MetricAxis(minimum: start, maximum: max(end, start + step), ticks: ticks)
    }

    static func spo2Ticks(bottom: Double, top: Double) -> [Double] {
        let span = top - bottom
        let step = span <= 8 ? 2.0 : 5.0
        var ticks: [Double] = []
        var value = bottom
        while value <= top + 0.01 {
            ticks.append(value)
            value += step
        }
        if ticks.last != top { ticks.append(top) }
        return ticks
    }

    static func niceStep(_ maximum: Double) -> Double {
        let raw = maximum / 4
        let magnitude = pow(10, floor(log10(max(raw, 1))))
        let normalized = raw / magnitude
        let nice: Double
        if normalized <= 1 { nice = 1 }
        else if normalized <= 2 { nice = 2 }
        else if normalized <= 5 { nice = 5 }
        else { nice = 10 }
        return nice * magnitude
    }

    // MARK: - Stats

    static func stats(_ samples: [MetricSample], kind: MetricDetailKind) -> MetricPeriodStats {
        guard !samples.isEmpty else {
            return MetricPeriodStats(minimum: nil, average: nil, maximum: nil, minimumSecondary: nil, averageSecondary: nil, maximumSecondary: nil, count: 0)
        }
        if kind == .bloodPressure {
            let pairs = samples.filter { $0.secondary != nil }
            guard let low = pairs.min(by: { $0.value < $1.value }),
                  let high = pairs.max(by: { $0.value < $1.value }) else {
                return MetricPeriodStats(minimum: nil, average: nil, maximum: nil, minimumSecondary: nil, averageSecondary: nil, maximumSecondary: nil, count: 0)
            }
            return MetricPeriodStats(
                minimum: low.value,
                average: mean(pairs.map(\.value)),
                maximum: high.value,
                minimumSecondary: low.secondary,
                averageSecondary: mean(pairs.compactMap(\.secondary)),
                maximumSecondary: high.secondary,
                count: pairs.count
            )
        }
        if kind == .steps {
            let total = samples.map(\.value).max()
            return MetricPeriodStats(minimum: nil, average: total, maximum: total, minimumSecondary: nil, averageSecondary: nil, maximumSecondary: nil, count: samples.count)
        }
        let values = samples.map(\.value)
        return MetricPeriodStats(
            minimum: values.min(),
            average: mean(values),
            maximum: values.max(),
            minimumSecondary: nil,
            averageSecondary: nil,
            maximumSecondary: nil,
            count: values.count
        )
    }

    static func stepPeriodStats(dailyTotals: [Double]) -> (total: Double?, average: Double?, maximum: Double?) {
        guard !dailyTotals.isEmpty else { return (nil, nil, nil) }
        let total = dailyTotals.reduce(0, +)
        return (total, total / Double(dailyTotals.count), dailyTotals.max())
    }

    static func recent(_ samples: [MetricSample], limit: Int = 3) -> [MetricSample] {
        Array(samples.sorted { $0.date > $1.date }.prefix(limit))
    }

    static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    static func dayKey(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// A day aggregate must not be shown as a clock time.
    static func showsClockTime(period: PulsePeriod, isAggregate: Bool) -> Bool {
        period == .day && !isAggregate
    }

    /// Month title uses the calendar month only when the loaded window stays inside one month.
    static func monthTitleDate(start: Date, end: Date, calendar: Calendar) -> Date? {
        let startParts = calendar.dateComponents([.year, .month], from: start)
        let endParts = calendar.dateComponents([.year, .month], from: end)
        guard startParts.year == endParts.year, startParts.month == endParts.month else { return nil }
        return end
    }

    static func historyDays(_ dates: [Date], calendar: Calendar) -> [Date] {
        var seen = Set<String>()
        var days: [Date] = []
        for date in dates.sorted(by: >) {
            let day = calendar.startOfDay(for: date)
            let key = dayKey(day, calendar: calendar)
            if seen.insert(key).inserted { days.append(day) }
        }
        return days
    }

    static func stepDaySummary(points: [MetricPlotPoint], dayTotal: Double?) -> (total: Double?, average: Double?, maximum: Double?, hourly: Bool) {
        let hourly = points.count > 1
        if hourly {
            let values = points.map(\.value)
            return (dayTotal, mean(values), values.max(), true)
        }
        return (dayTotal, dayTotal, dayTotal, false)
    }
}
#endif
