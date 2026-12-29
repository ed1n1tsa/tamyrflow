import Auth
import Combine
import Foundation
import Supabase

@MainActor
final class IndicatorsService: ObservableObject {
    @Published var period: IndicatorsPeriod = .days7
    /// Inclusive end day (local start-of-day).
    @Published var rangeEnd: Date = Calendar.current.startOfDay(for: Date())
    @Published private(set) var cards: [IndicatorCardModel] = []
    @Published private(set) var isLoading = false
    @Published var lastError: String?
    #if TAMYRFLOW_BETA
    /// Recent measurements from the same refresh that builds the cards. Used by home mini charts.
    @Published private(set) var recentSamples: [DashboardRecentSample] = []
    /// Daily values of the period immediately before the selected one. Missing days are omitted.
    @Published private(set) var previousDays: [String: [IndicatorDayPoint]] = [:]
    #endif

    private let auth: AuthService
    private var refreshTask: Task<Void, Never>?

    init(auth: AuthService) {
        self.auth = auth
        cards = IndicatorKind.firstReleaseCases.map { emptyCard(for: $0) }
        #if TAMYRFLOW_BETA
        restoreCards()
        #endif
    }

    #if TAMYRFLOW_BETA
    /// The default week is kept on the phone, so a start without internet is not empty.
    private struct SavedCards: Codable {
        var userID: UUID
        var cards: [IndicatorCardModel]
    }

    private static let cardsKey = "tamyrflow.indicators.week"

    private func saveCards(userID: UUID) {
        guard period == .days7, Calendar.current.isDateInToday(rangeEnd) else { return }
        UserDefaults.standard.set(try? JSONEncoder().encode(SavedCards(userID: userID, cards: cards)), forKey: Self.cardsKey)
    }

    private func restoreCards() {
        guard let uid = auth.session?.user.id,
              let data = UserDefaults.standard.data(forKey: Self.cardsKey),
              let saved = try? JSONDecoder().decode(SavedCards.self, from: data), saved.userID == uid else { return }
        cards = saved.cards
    }
    #endif

    var rangeStart: Date {
        let cal = Calendar.current
        return cal.date(byAdding: .day, value: -(period.dayCount - 1), to: rangeEnd)
            ?? rangeEnd.addingTimeInterval(-Double(period.dayCount - 1) * 86_400)
    }

    func setPeriod(_ period: IndicatorsPeriod) async {
        self.period = period
        #if !TAMYRFLOW_BETA
        rangeEnd = Calendar.current.startOfDay(for: Date())
        #endif
        await refresh()
    }

    func setRangeEnd(_ date: Date) async {
        rangeEnd = Calendar.current.startOfDay(for: date)
        await refresh()
    }

    #if TAMYRFLOW_BETA
    private var requests = LatestRequest()
    private var throttle = RefreshThrottle(interval: 30)
    private var day = DayAnchor()
    private var runningRange: (IndicatorsPeriod, Date)?

    func refreshIfStale() async {
        if let today = day.advance(rangeEnd) {
            rangeEnd = today
            await refresh()
            return
        }
        guard throttle.shouldRun() else { return }
        await refresh()
    }

    func refreshIfDayChanged() async {
        guard let today = day.advance(rangeEnd) else { return }
        rangeEnd = today
        await refresh()
    }

    /// The same range joins a running request. Another range replaces it, and the older answer is dropped.
    func refresh() async {
        _ = throttle.shouldRun(force: true)
        if let refreshTask, let runningRange, runningRange.0 == period, runningRange.1 == rangeEnd {
            await refreshTask.value
            return
        }
        refreshTask?.cancel()
        let token = requests.begin()
        runningRange = (period, rangeEnd)
        let task = Task { await self.performRefresh(token: token) }
        refreshTask = task
        await task.value
        if requests.isCurrent(token) {
            refreshTask = nil
            runningRange = nil
        }
    }

    private func performRefresh(token: Int) async {
        guard let uid = auth.session?.user.id else {
            cards = IndicatorKind.firstReleaseCases.map { emptyCard(for: $0) }
            recentSamples = []
            previousDays = [:]
            return
        }
        isLoading = true
        lastError = nil
        defer { if requests.isCurrent(token) { isLoading = false } }

        let cal = Calendar.current
        let start = rangeStart
        let end = rangeEnd
        let endExclusive = cal.date(byAdding: .day, value: 1, to: end) ?? end.addingTimeInterval(86_400)
        let previousStart = cal.date(byAdding: .day, value: -period.dayCount, to: start) ?? start
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        struct Row: Decodable {
            let metric: String
            let value: Double
            let value_secondary: Double?
            let recorded_at: String
        }

        do {
            let newestFirst: [Row] = try await PagedQuery.rows { first, last in
                let response: PostgrestResponse<[Row]> = try await auth.client
                    .from("measurements")
                    .select("metric,value,value_secondary,recorded_at")
                    .eq("user_id", value: uid.uuidString)
                    .gte("recorded_at", value: iso.string(from: previousStart))
                    .lt("recorded_at", value: iso.string(from: endExclusive))
                    .order("recorded_at", ascending: false)
                    .order("id", ascending: false)
                    .range(from: first, to: last)
                    .execute()
                return response.value
            }
            guard requests.isCurrent(token) else { return }
            let parsed: [(metric: String, value: Double, value_secondary: Double?, recorded_at: Date)] = newestFirst.reversed().compactMap { row in
                guard let date = Self.parseTimestamp(row.recorded_at) else { return nil }
                return (row.metric, row.value, row.value_secondary, date)
            }
            let currentRows = parsed.filter { $0.recorded_at >= start }
            cards = IndicatorKind.firstReleaseCases.map { kind in
                buildCard(kind: kind, rows: currentRows.filter { $0.metric == kind.metricKey }, start: start, end: end)
            }
            var previous: [String: [IndicatorDayPoint]] = [:]
            let previousEnd = cal.date(byAdding: .day, value: -1, to: start) ?? start
            for kind in IndicatorKind.firstReleaseCases {
                let card = buildCard(
                    kind: kind,
                    rows: parsed.filter { $0.metric == kind.metricKey && $0.recorded_at < start },
                    start: previousStart,
                    end: previousEnd
                )
                previous[kind.metricKey] = card.series
            }
            previousDays = previous
            recentSamples = currentRows.suffix(400).map {
                DashboardRecentSample(metric: $0.metric, value: $0.value, secondary: $0.value_secondary, recordedAt: $0.recorded_at)
            }
            saveCards(userID: uid)
        } catch {
            guard requests.isCurrent(token), !RequestCancellation.isCancellation(error) else { return }
            print("[Indicators] load failed: \(error)")
            lastError = error.localizedDescription
        }
    }
    #else
    func refresh() async {
        await performRefresh()
    }
    #endif

    #if !TAMYRFLOW_BETA
    private func performRefresh() async {
        guard let uid = auth.session?.user.id else {
            cards = IndicatorKind.firstReleaseCases.map { emptyCard(for: $0) }
            return
        }
        isLoading = true
        lastError = nil
        defer { isLoading = false }

        let cal = Calendar.current
        let start = rangeStart
        let endExclusive = cal.date(byAdding: .day, value: 1, to: rangeEnd) ?? rangeEnd.addingTimeInterval(86_400)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        struct Row: Decodable {
            let metric: String
            let value: Double
            let value_secondary: Double?
            let recorded_at: String
        }

        do {
            #if TAMYRFLOW_BETA
            let newestFirst: [Row] = try await PagedQuery.rows { first, last in
                let response: PostgrestResponse<[Row]> = try await auth.client
                    .from("measurements")
                    .select("metric,value,value_secondary,recorded_at")
                    .eq("user_id", value: uid.uuidString)
                    .gte("recorded_at", value: iso.string(from: start))
                    .lt("recorded_at", value: iso.string(from: endExclusive))
                    .order("recorded_at", ascending: false)
                    .order("id", ascending: false)
                    .range(from: first, to: last)
                    .execute()
                return response.value
            }
            let rows = Array(newestFirst.reversed())
            #else
            let response: PostgrestResponse<[Row]> = try await auth.client
                .from("measurements")
                .select("metric,value,value_secondary,recorded_at")
                .eq("user_id", value: uid.uuidString)
                .gte("recorded_at", value: iso.string(from: start))
                .lt("recorded_at", value: iso.string(from: endExclusive))
                .order("recorded_at", ascending: true)
                .execute()
            let rows = response.value
            #endif

            let parsed: [(metric: String, value: Double, value_secondary: Double?, recorded_at: Date)] = rows.compactMap { row in
                guard let date = Self.parseTimestamp(row.recorded_at) else { return nil }
                return (row.metric, row.value, row.value_secondary, date)
            }

            var built: [IndicatorCardModel] = []
            for kind in IndicatorKind.firstReleaseCases {
                let rows = parsed.filter { $0.metric == kind.metricKey }
                built.append(buildCard(kind: kind, rows: rows, start: start, end: rangeEnd))
            }
            cards = built
            #if TAMYRFLOW_BETA
            saveCards(userID: uid)
            #endif
        } catch {
            #if TAMYRFLOW_BETA
            if RequestCancellation.isCancellation(error) {
                return
            }
            lastError = error.localizedDescription
            #else
            lastError = error.localizedDescription
            cards = IndicatorKind.firstReleaseCases.map { emptyCard(for: $0) }
            #endif
        }
    }
    #endif

    // MARK: - Builders

    private func emptyCard(for kind: IndicatorKind) -> IndicatorCardModel {
        IndicatorCardModel(
            kind: kind,
            primaryValue: nil,
            secondaryValue: nil,
            trendPercent: nil,
            series: placeholderSeries()
        )
    }

    private func placeholderSeries() -> [IndicatorDayPoint] {
        let cal = Calendar.current
        var points: [IndicatorDayPoint] = []
        var day = rangeStart
        while day <= rangeEnd {
            let key = GoalPeriodMath.dateOnlyString(day)
            points.append(IndicatorDayPoint(dayKey: key, date: day, value: 0, valueSecondary: nil))
            day = cal.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        }
        return points
    }

    private func buildCard(
        kind: IndicatorKind,
        rows: [(metric: String, value: Double, value_secondary: Double?, recorded_at: Date)],
        start: Date,
        end: Date
    ) -> IndicatorCardModel {
        let cal = Calendar.current
        var byDay: [String: (sum: Double, sum2: Double, count: Int, last: Double, last2: Double?)] = [:]

        for r in rows {
            let day = cal.startOfDay(for: r.recorded_at)
            let key = GoalPeriodMath.dateOnlyString(day)
            var bucket = byDay[key] ?? (0, 0, 0, 0, nil)
            switch kind {
            case .steps, .sleep:
                // Daily totals — keep max (device upsert grows through the day).
                bucket.sum = max(bucket.sum, r.value)
                bucket.count = 1
                bucket.last = bucket.sum
            case .bloodPressure:
                bucket.sum += r.value
                bucket.sum2 += r.value_secondary ?? 0
                bucket.count += 1
                bucket.last = r.value
                bucket.last2 = r.value_secondary
            default:
                bucket.sum += r.value
                bucket.count += 1
                bucket.last = r.value
            }
            byDay[key] = bucket
        }

        var series: [IndicatorDayPoint] = []
        var day = start
        while day <= end {
            let key = GoalPeriodMath.dateOnlyString(day)
            if let b = byDay[key], b.count > 0 {
                let value: Double
                let secondary: Double?
                switch kind {
                case .steps, .sleep:
                    value = b.sum
                    secondary = nil
                case .bloodPressure:
                    value = b.last
                    secondary = b.last2
                default:
                    value = b.sum / Double(b.count)
                    secondary = nil
                }
                series.append(IndicatorDayPoint(dayKey: key, date: day, value: value, valueSecondary: secondary))
            } else {
                series.append(IndicatorDayPoint(dayKey: key, date: day, value: 0, valueSecondary: nil))
            }
            day = cal.date(byAdding: .day, value: 1, to: day) ?? day.addingTimeInterval(86_400)
        }

        let nonzero = series.filter { $0.value > 0 }
        let primary: Double?
        let secondary: Double?
        if let last = nonzero.last {
            primary = last.value
            secondary = last.valueSecondary
        } else {
            primary = nil
            secondary = nil
        }

        let trend = trendPercent(from: nonzero.map(\.value))
        return IndicatorCardModel(
            kind: kind,
            primaryValue: primary,
            secondaryValue: secondary,
            trendPercent: trend,
            series: series,
            lastValue: rows.last?.value,
            lastSecondary: rows.last?.value_secondary,
            lastRecordedAt: rows.last?.recorded_at
        )
    }

    /// Compare mean of second half vs first half of nonzero samples.
    private func trendPercent(from values: [Double]) -> Double? {
        guard values.count >= 2 else { return nil }
        let mid = values.count / 2
        let first = Array(values.prefix(mid))
        let second = Array(values.suffix(values.count - mid))
        guard !first.isEmpty, !second.isEmpty else { return nil }
        let a = first.reduce(0, +) / Double(first.count)
        let b = second.reduce(0, +) / Double(second.count)
        guard a > 0 else { return nil }
        return ((b - a) / a) * 100.0
    }

    static func parseTimestamp(_ raw: String) -> Date? {
        let frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = frac.date(from: raw) { return d }
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: raw) { return d }
        // Postgres / PostgREST sometimes omit `T` or fractional seconds.
        let df = DateFormatter()
        df.locale = Locale(identifier: "en_US_POSIX")
        df.timeZone = TimeZone(secondsFromGMT: 0)
        for format in [
            "yyyy-MM-dd'T'HH:mm:ssXXXXX",
            "yyyy-MM-dd HH:mm:ssXXXXX",
            "yyyy-MM-dd'T'HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd HH:mm:ss.SSSXXXXX",
            "yyyy-MM-dd'T'HH:mm:ss",
            "yyyy-MM-dd HH:mm:ss"
        ] {
            df.dateFormat = format
            if let d = df.date(from: raw) { return d }
        }
        return nil
    }
}
