import Foundation
import Supabase

/// Persists Veepoo band day totals into Supabase for Activity + Goals (source = device).
@MainActor
enum WatchMetricsBridge {
    #if TAMYRFLOW_BETA
    private static var inFlight: Task<Void, Never>?
    private static var lastSaved: (totals: String, at: Date)?

    /// The step poll, launch and watch sync report the same totals. One write at a time prevents a second
    /// row for the day, and unchanged totals are not sent again for 10 minutes.
    static func persistBandDayTotals(
        auth: AuthService,
        steps: Int?,
        caloriesKcal: Double?,
        sleepMinutes: Int?,
        day: Date = Date()
    ) async {
        guard let userId = auth.session?.user.id else { return }
        while let running = inFlight { await running.value }
        let totals = "\(userId)|\(GoalPeriodMath.dateOnlyString(day))|\(steps ?? 0)|\(caloriesKcal ?? 0)|\(sleepMinutes ?? 0)"
        if let lastSaved, lastSaved.totals == totals, Date().timeIntervalSince(lastSaved.at) < 600 { return }
        let task = Task {
            let saved = await writeBandDayTotals(auth: auth, steps: steps, caloriesKcal: caloriesKcal, sleepMinutes: sleepMinutes, day: day)
            lastSaved = saved ? (totals, Date()) : nil
            inFlight = nil
        }
        inFlight = task
        await task.value
    }
    #else
    static func persistBandDayTotals(
        auth: AuthService,
        steps: Int?,
        caloriesKcal: Double?,
        sleepMinutes: Int?,
        day: Date = Date()
    ) async {
        await writeBandDayTotals(auth: auth, steps: steps, caloriesKcal: caloriesKcal, sleepMinutes: sleepMinutes, day: day)
    }
    #endif

    /// False when a measurement row was not saved.
    @discardableResult
    private static func writeBandDayTotals(
        auth: AuthService,
        steps: Int?,
        caloriesKcal: Double?,
        sleepMinutes: Int?,
        day: Date
    ) async -> Bool {
        guard let userId = auth.session?.user.id else { return false }
        var saved = true
        let hasSteps = (steps ?? 0) > 0
        let hasCal = (caloriesKcal ?? 0) > 0
        let hasSleep = (sleepMinutes ?? 0) > 0
        guard hasSteps || hasCal || hasSleep else { return true }

        let cal = Calendar.current
        let dayStart = cal.startOfDay(for: day)
        let recordedAt = cal.date(byAdding: .hour, value: 12, to: dayStart) ?? dayStart

        if let steps, steps > 0 {
            saved = await upsertDayMeasurement(
                auth: auth,
                userId: userId,
                metric: "steps",
                value: Double(steps),
                unit: "steps",
                recordedAt: recordedAt,
                dayStart: dayStart
            ) && saved
            await setGoalProgressAbsolute(
                auth: auth,
                userId: userId,
                category: .steps,
                value: Double(steps),
                day: dayStart
            )
        }

        if let caloriesKcal, caloriesKcal > 0 {
            saved = await upsertDayMeasurement(
                auth: auth,
                userId: userId,
                metric: "calories",
                value: caloriesKcal,
                unit: "kcal",
                recordedAt: recordedAt,
                dayStart: dayStart
            ) && saved
            await setGoalProgressAbsolute(
                auth: auth,
                userId: userId,
                category: .activity,
                value: caloriesKcal,
                day: dayStart
            )
        }

        if let sleepMinutes, sleepMinutes > 0 {
            saved = await upsertDayMeasurement(
                auth: auth,
                userId: userId,
                metric: "sleep",
                value: Double(sleepMinutes),
                unit: "minutes",
                recordedAt: recordedAt,
                dayStart: dayStart
            ) && saved
            await setGoalProgressAbsolute(
                auth: auth,
                userId: userId,
                category: .sleep,
                value: Double(sleepMinutes) / 60.0,
                day: dayStart
            )
        }
        return saved
    }

    /// Backward-compatible wrapper used by older call sites.
    static func persistStepsAndSleep(
        auth: AuthService,
        steps: Int?,
        sleepMinutes: Int?,
        day: Date = Date()
    ) async {
        await persistBandDayTotals(
            auth: auth,
            steps: steps,
            caloriesKcal: nil,
            sleepMinutes: sleepMinutes,
            day: day
        )
    }

    // MARK: - measurements

    private static func upsertDayMeasurement(
        auth: AuthService,
        userId: UUID,
        metric: String,
        value: Double,
        unit: String,
        recordedAt: Date,
        dayStart: Date
    ) async -> Bool {
        let cal = Calendar.current
        let dayEnd = cal.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart.addingTimeInterval(86_400)
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]

        struct Existing: Decodable {
            let id: UUID
            let value: Double
        }

        let response: PostgrestResponse<[Existing]>? = try? await auth.client
            .from("measurements")
            .select("id,value")
            .eq("user_id", value: userId.uuidString)
            .eq("metric", value: metric)
            .eq("source", value: "device")
            .gte("recorded_at", value: iso.string(from: dayStart))
            .lt("recorded_at", value: iso.string(from: dayEnd))
            .order("recorded_at", ascending: false)
            .limit(1)
            .execute()
        #if TAMYRFLOW_BETA
        // A failed lookup does not mean that the row is missing. Inserting now would duplicate the day.
        guard response != nil else { return false }
        #endif
        if let row = response?.value.first {
            let next = max(row.value, value)
            struct Patch: Encodable {
                let value: Double
                let unit: String
                let recorded_at: String
            }
            let updated = try? await auth.client
                .from("measurements")
                .update(
                    Patch(
                        value: next,
                        unit: unit,
                        recorded_at: iso.string(from: recordedAt)
                    )
                )
                .eq("id", value: row.id.uuidString)
                .execute()
            return updated != nil
        }

        struct Insert: Encodable {
            let user_id: String
            let metric: String
            let value: Double
            let unit: String
            let recorded_at: String
            let source: String
        }
        let inserted = try? await auth.client
            .from("measurements")
            .insert(
                Insert(
                    user_id: userId.uuidString,
                    metric: metric,
                    value: value,
                    unit: unit,
                    recorded_at: iso.string(from: recordedAt),
                    source: "device"
                )
            )
            .execute()
        return inserted != nil
    }

    // MARK: - goal_progress

    private static func setGoalProgressAbsolute(
        auth: AuthService,
        userId: UUID,
        category: GoalCategory,
        value: Double,
        day: Date
    ) async {
        guard value > 0 else { return }

        struct GoalRow: Decodable {
            let id: UUID
            let period: GoalPeriod
        }

        guard let goals: PostgrestResponse<[GoalRow]> = try? await auth.client
            .from("goals")
            .select("id,period")
            .eq("user_id", value: userId.uuidString)
            .eq("category", value: category.rawValue)
            .eq("is_active", value: true)
            .limit(1)
            .execute(),
              let goal = goals.value.first
        else { return }

        let periodStart = GoalPeriodMath.periodStart(for: goal.period, now: day)
        let startStr = GoalPeriodMath.dateOnlyString(periodStart)

        do {
            try await GoalProgressStore.raise(
                client: auth.client,
                goalId: goal.id,
                userId: userId,
                periodStart: startStr,
                to: value
            )
        } catch {
            // Goal progress must not stop steps and calories. The status is kept for the Beta report.
            print("[Goals] device progress not saved: \(GoalProgressStore.lastStatus)")
        }
    }
}
