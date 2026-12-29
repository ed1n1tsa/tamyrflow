#if TAMYRFLOW_BETA
import Foundation
import Supabase

// Supabase encodes RPC arguments outside the caller's actor.
private nonisolated struct HRVMergeBatch: Encodable, Sendable {
    let p_user_id: String
    let p_device_key: String
    let p_days: [HRVCloudDay]
}

@MainActor
struct HRVSupabase: HRVCloudTransport {
    let client: SupabaseClient

    /// A fresh install can restore the latest watch even before Bluetooth reconnects.
    func latestDevice(account: String) async throws -> String? {
        struct Row: Decodable { let device_key: String }
        let response: PostgrestResponse<[Row]> = try await client.from("hrv_days")
            .select("device_key").eq("user_id", value: account)
            .order("day", ascending: false).order("updated_at", ascending: false)
            .limit(1).execute()
        return response.value.first?.device_key
    }

    func fetch(_ scope: HRVCloudScope) async throws -> [HRVCloudDay] {
        // At most 201 UTC days intersect the rolling 200-day local history.
        let oldest = Date().addingTimeInterval(-Double(HRVHistoryLogic.keptDays) * 86400)
        let utc = HRVDiagnosticsLogic.calendar(timeZone: TimeZone(secondsFromGMT: 0)!)
        let response: PostgrestResponse<[HRVCloudDay]> = try await client.from("hrv_days")
            .select("day,seconds_utc,values_ms,offsets_min")
            .eq("user_id", value: scope.account).eq("device_key", value: scope.deviceKey)
            .gte("day", value: HRVDiagnosticsLogic.dayKey(oldest, calendar: utc))
            .order("day", ascending: false).execute()
        return response.value
    }

    func merge(_ days: [HRVCloudDay], for scope: HRVCloudScope) async throws -> [HRVCloudDay] {
        let batch = HRVMergeBatch(p_user_id: scope.account, p_device_key: scope.deviceKey, p_days: days)
        let response: PostgrestResponse<[HRVCloudDay]> = try await client
            .rpc("merge_hrv_days", params: batch)
            .select("day,seconds_utc,values_ms,offsets_min").execute()
        return response.value
    }

    static func missingMigration(_ error: Error) -> Bool {
        guard let code = (error as? PostgrestError)?.code else { return false }
        return ["42P01", "42883", "PGRST202", "PGRST205"].contains(code)
    }
}
#endif
