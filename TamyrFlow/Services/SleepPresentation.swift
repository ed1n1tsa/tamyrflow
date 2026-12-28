import Foundation

/// Shows minutes as hours and minutes: «10 ч 10 мин», «5 ч», «45 мин», «0 мин».
/// The patterns come from the localization, so the formatter itself knows no language.
struct DurationFormatter {
    /// `%d ч`
    let hours: String
    /// `%d мин`
    let minutes: String
    /// `%d ч %d мин`
    let hoursAndMinutes: String

    func string(_ totalMinutes: Int) -> String {
        let value = max(totalMinutes, 0)
        let h = value / 60
        let m = value % 60
        if h == 0 { return String(format: minutes, m) }
        if m == 0 { return String(format: hours, h) }
        return String(format: hoursAndMinutes, h, m)
    }
}

enum SleepStage: Int, Codable, CaseIterable {
    case awake
    case insomnia
    case rem
    case light
    case deep

    /// Values of `VPAccurateSleepModel.parseSleepLine`.
    init?(sdkValue: Int?) {
        switch sdkValue {
        case 0: self = .deep
        case 1: self = .light
        case 2: self = .rem
        case 3: self = .insomnia
        case 4: self = .awake
        default: return nil
        }
    }

    var isSleep: Bool { self == .rem || self == .light || self == .deep }
}

/// One sleep session as the watch saved it. Nil means the watch gave no value.
struct SleepSession: Codable, Equatable, Identifiable {
    var id: String
    var start: Date?
    var end: Date?
    var totalMinutes: Int?
    var deepMinutes: Int?
    var lightMinutes: Int?
    var remMinutes: Int?
    var awakeMinutes: Int?
    var awakenings: Int?
    var spans: [SleepSpan] = []

    var hasData: Bool {
        (totalMinutes ?? 0) > 0 || !spans.isEmpty
            || [deepMinutes, lightMinutes, remMinutes].contains { ($0 ?? 0) > 0 }
    }
}

struct SleepSpan: Codable, Equatable, Identifiable {
    var stage: SleepStage
    var start: Date
    var end: Date

    var id: Date { start }
    var minutes: Int { Int((end.timeIntervalSince(start) / 60).rounded()) }
}

struct SleepStageShare: Equatable, Identifiable {
    var stage: SleepStage
    var minutes: Int?
    /// Share of the sleep time. Nil for awake and when there is nothing to compare with.
    var percent: Int?
    /// Length of the progress bar, 0...1.
    var fraction: Double

    var id: SleepStage { stage }
}

enum SleepPresentation {
    // MARK: - Time

    /// The watch gives full dates. When both times carry the same day and waking is earlier, the sleep began the evening before.
    static func interval(start: Date?, end: Date?, calendar: Calendar = .current) -> (start: Date?, end: Date?) {
        guard let start, let end, end <= start, calendar.isDate(start, inSameDayAs: end), end != start else {
            return (start, end)
        }
        return (calendar.date(byAdding: .day, value: -1, to: start) ?? start, end)
    }

    /// Joins neighbouring points of one stage. Unknown points stay gaps.
    static func spans(stages: [Int?], start: Date, pointSeconds: Int) -> [SleepSpan] {
        let step = TimeInterval(pointSeconds > 0 ? pointSeconds : 60)
        var result: [SleepSpan] = []
        var index = 0
        while index < stages.count {
            guard let stage = SleepStage(sdkValue: stages[index]) else {
                index += 1
                continue
            }
            var next = index + 1
            while next < stages.count, SleepStage(sdkValue: stages[next]) == stage { next += 1 }
            result.append(SleepSpan(
                stage: stage,
                start: start.addingTimeInterval(step * Double(index)),
                end: start.addingTimeInterval(step * Double(next))
            ))
            index = next
        }
        return result
    }

    // MARK: - Shares

    /// Deep, light and REM are shares of the sleep time. Awake is shown beside them and is not part of the 100%.
    static func shares(_ session: SleepSession) -> [SleepStageShare] {
        func known(_ value: Int?) -> Int? {
            guard let value, value >= 0 else { return nil }
            return value
        }
        var sleep: [(SleepStage, Int?)] = [
            (.deep, known(session.deepMinutes)),
            (.light, known(session.lightMinutes)),
            (.rem, known(session.remMinutes))
        ]
        let sum = sleep.compactMap(\.1).reduce(0, +)
        let total = known(session.totalMinutes) ?? 0
        // A night with sleep but every stage at zero has no stage data.
        if total > 0, sum == 0 { sleep = sleep.map { ($0.0, nil) } }
        let base = total > 0 ? total : sum

        var result = sleep.map { stage, minutes -> SleepStageShare in
            guard let minutes, base > 0 else {
                return SleepStageShare(stage: stage, minutes: minutes, percent: nil, fraction: 0)
            }
            let fraction = min(Double(minutes) / Double(base), 1)
            return SleepStageShare(stage: stage, minutes: minutes, percent: Int((fraction * 100).rounded()), fraction: fraction)
        }
        let awake = known(session.awakeMinutes)
        let awakeFraction = base > 0 ? min(Double(awake ?? 0) / Double(base), 1) : 0
        result.append(SleepStageShare(stage: .awake, minutes: awake, percent: nil, fraction: awakeFraction))
        return result
    }

    // MARK: - Days

    static func day(_ date: Date, offset: Int = 0, now: Date = Date(), calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        let moved = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: date)) ?? today
        return min(moved, today)
    }

    /// The session shown first: the one that ended last, as on the home screen.
    static func ordered(_ sessions: [SleepSession]) -> [SleepSession] {
        sessions.filter(\.hasData).sorted { lhs, rhs in
            let left = lhs.end ?? .distantPast
            let right = rhs.end ?? .distantPast
            if left != right { return left > right }
            return (lhs.totalMinutes ?? 0) > (rhs.totalMinutes ?? 0)
        }
    }
}

/// Horizontal layout of the hypnogram. Positions are shares of the width, 0...1.
struct SleepTimeline: Equatable {
    let start: Date
    let end: Date
    let spans: [SleepSpan]
    /// Whole hours inside the range.
    let hours: [Date]

    init?(_ session: SleepSession, calendar: Calendar = .current) {
        guard let first = session.spans.first, let last = session.spans.last else { return nil }
        var lower = min(session.start ?? first.start, first.start)
        var upper = max(session.end ?? last.end, last.end)
        guard upper > lower else { return nil }
        // A short sleep may hold no whole hour. The axis then reaches the hours around it.
        if Self.wholeHours(from: lower, to: upper, calendar: calendar).count < 2 {
            lower = calendar.dateInterval(of: .hour, for: lower)?.start ?? lower
            if let hour = calendar.dateInterval(of: .hour, for: upper), hour.start < upper { upper = hour.end }
        }
        start = lower
        end = upper
        spans = session.spans
        hours = Self.wholeHours(from: lower, to: upper, calendar: calendar)
    }

    private static func wholeHours(from lower: Date, to upper: Date, calendar: Calendar) -> [Date] {
        guard var hour = calendar.dateInterval(of: .hour, for: lower) else { return [] }
        var result: [Date] = []
        while hour.start <= upper, result.count < 72 {
            if hour.start >= lower { result.append(hour.start) }
            guard let next = calendar.dateInterval(of: .hour, for: hour.end), next.start > hour.start else { break }
            hour = next
        }
        return result
    }

    var levels: [SleepStage] {
        let hasInsomnia = spans.contains { $0.stage == .insomnia }
        return SleepStage.allCases.filter { $0 != .insomnia || hasInsomnia }
    }

    func position(of date: Date) -> Double {
        date.timeIntervalSince(start) / end.timeIntervalSince(start)
    }

    func frame(of span: SleepSpan, width: Double) -> (x: Double, width: Double) {
        let left = position(of: span.start) * width
        return (left, position(of: span.end) * width - left)
    }

    func span(at position: Double) -> SleepSpan? {
        let date = start.addingTimeInterval(end.timeIntervalSince(start) * min(max(position, 0), 1))
        if let last = spans.last, date == last.end { return last }
        return spans.first { $0.start <= date && date < $0.end }
    }

    /// Hour labels that fit side by side. `center` is in points and keeps each label inside the width.
    func labels(width: Double, labelWidth: Double, gap: Double = 8, calendar: Calendar = .current) -> [(date: Date, center: Double)] {
        guard width > 0, labelWidth > 0, !hours.isEmpty else { return [] }
        let hourWidth = 3600 / end.timeIntervalSince(start) * width
        let needed = labelWidth + gap
        let step = [1, 2, 3, 4, 6, 8, 12].first { Double($0) * hourWidth >= needed } ?? 24
        var result: [(date: Date, center: Double)] = []
        for hour in hours where calendar.component(.hour, from: hour) % step == 0 {
            let center = min(max(position(of: hour) * width, labelWidth / 2), width - labelWidth / 2)
            if let previous = result.last, center - previous.center < needed { continue }
            result.append((hour, center))
        }
        if result.isEmpty, let first = hours.first {
            result.append((first, min(max(position(of: first) * width, labelWidth / 2), width - labelWidth / 2)))
        }
        return result
    }
}
