import Foundation
import Supabase

/// The only writer of `goal_progress`.
///
/// `goal_progress_unique_period` is UNIQUE (goal_id, period_start). Goals, Profile and the step poll
/// write the same row concurrently, so a SELECT followed by an INSERT can violate it.
/// Every write here starts with INSERT ... ON CONFLICT (goal_id, period_start) DO NOTHING.
@MainActor
enum GoalProgressStore {
    private static let conflictColumns = "goal_id,period_start"
    /// Result of the last write for the diagnostic report. Holds no values or identifiers.
    private(set) static var lastStatus = "not_run"

    private struct NewRow: Encodable {
        let goal_id: String
        let user_id: String
        let period_start: String
        let current_value: Double
        let source: String
    }

    private struct Patch: Encodable {
        let current_value: Double
        let source: String
    }

    /// Returns the row of this period, creating an empty one when it does not exist.
    static func row(client: SupabaseClient, goalId: UUID, userId: UUID, periodStart: String) async throws -> GoalProgress? {
        try await tracked {
            if let existing = try await fetch(client: client, goalId: goalId, periodStart: periodStart) {
                return existing
            }
            try await insertIfMissing(client: client, goalId: goalId, userId: userId, periodStart: periodStart, value: 0, source: "manual")
            return try await fetch(client: client, goalId: goalId, periodStart: periodStart)
        }
    }

    /// Device totals only grow within a period. The comparison runs in the database, so a slower
    /// request with an older total cannot overwrite a newer one.
    static func raise(client: SupabaseClient, goalId: UUID, userId: UUID, periodStart: String, to value: Double) async throws {
        let rounded = (value * 100).rounded() / 100
        try await tracked {
            try await insertIfMissing(client: client, goalId: goalId, userId: userId, periodStart: periodStart, value: rounded, source: "device")
            try await client
                .from("goal_progress")
                .update(Patch(current_value: rounded, source: "device"))
                .eq("goal_id", value: goalId.uuidString)
                .eq("period_start", value: periodStart)
                .lt("current_value", value: rounded)
                .execute()
        }
    }

    /// Adds to the stored value. The update applies only if the value is still the one that was read.
    static func add(client: SupabaseClient, goalId: UUID, userId: UUID, periodStart: String, delta: Double) async throws {
        for _ in 0..<4 {
            guard let current = try await row(client: client, goalId: goalId, userId: userId, periodStart: periodStart) else {
                throw GoalProgressError.rowUnavailable
            }
            let next = max(0, ((current.currentValue + delta) * 100).rounded() / 100)
            let updated: [GoalProgress] = try await tracked {
                let response: PostgrestResponse<[GoalProgress]> = try await client
                    .from("goal_progress")
                    .update(Patch(current_value: next, source: "manual"))
                    .eq("id", value: current.id.uuidString)
                    .eq("current_value", value: current.currentValue)
                    .execute()
                return response.value
            }
            if !updated.isEmpty { return }
        }
        lastStatus = "failed:contention"
        throw GoalProgressError.contention
    }

    private static func fetch(client: SupabaseClient, goalId: UUID, periodStart: String) async throws -> GoalProgress? {
        let response: PostgrestResponse<[GoalProgress]> = try await client
            .from("goal_progress")
            .select()
            .eq("goal_id", value: goalId.uuidString)
            .eq("period_start", value: periodStart)
            .limit(1)
            .execute()
        return response.value.first
    }

    private static func insertIfMissing(
        client: SupabaseClient,
        goalId: UUID,
        userId: UUID,
        periodStart: String,
        value: Double,
        source: String
    ) async throws {
        try await client
            .from("goal_progress")
            .upsert(
                NewRow(
                    goal_id: goalId.uuidString,
                    user_id: userId.uuidString,
                    period_start: periodStart,
                    current_value: value,
                    source: source
                ),
                onConflict: conflictColumns,
                ignoreDuplicates: true
            )
            .execute()
    }

    private static func tracked<T>(_ work: () async throws -> T) async throws -> T {
        do {
            let result = try await work()
            lastStatus = "ok"
            return result
        } catch {
            if RequestCancellation.isCancellation(error) {
                lastStatus = "cancelled"
            } else if let error = error as? PostgrestError {
                lastStatus = "failed:\(error.code ?? "postgrest")"
            } else {
                lastStatus = "failed:network"
            }
            throw error
        }
    }
}

enum GoalProgressError: LocalizedError {
    case rowUnavailable
    case contention

    var errorDescription: String? { L10n.Goals.errorTitle }
}
