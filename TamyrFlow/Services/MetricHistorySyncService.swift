#if TAMYRFLOW_BETA
import Auth
import Combine
import Foundation
import Supabase
import VeepooBleSDK

/// Reads already stored watch history. Does not start a sensor measurement and does not call AllData.
@MainActor
final class MetricHistorySyncService: ObservableObject {
    static let shared = MetricHistorySyncService()

    struct LatestSample: Codable, Equatable {
        var metric: String
        var value: Double
        var secondary: Double?
        var recordedAt: Date
        var source: String
    }

    struct MetricStatus: Equatable {
        var supported: String
        var historyAvailable: String
        var source: String
        var recordCount: Int
        var reason: String
    }

    @Published private(set) var lastSuccessAt: Date?
    @Published private(set) var lastDurationMs: Int = 0
    @Published private(set) var lastError: String = ""
    @Published private(set) var statuses: [String: MetricStatus] = [:]
    @Published private(set) var latest: [String: LatestSample] = [:]

    private var syncTask: Task<Void, Never>?
    private weak var ble: BleService?
    private weak var health: VeepooHealthService?
    private weak var auth: AuthService?
    private let staleAfter: TimeInterval = 15 * 60

    func attach(ble: BleService, health: VeepooHealthService, auth: AuthService) {
        self.ble = ble
        self.health = health
        self.auth = auth
        loadCache()
    }

    func sync(reason: String, force: Bool) async {
        if let syncTask {
            await syncTask.value
            return
        }
        if !force, let lastSuccessAt, Date().timeIntervalSince(lastSuccessAt) < staleAfter {
            return
        }
        let task = Task { await self.performSync(reason: reason) }
        syncTask = task
        await task.value
        if syncTask == task { syncTask = nil }
    }

    func noteManualSample(metric: String, value: Double, secondary: Double?, recordedAt: Date) {
        guard value > 0 else { return }
        latest[metric] = LatestSample(
            metric: metric,
            value: value,
            secondary: secondary,
            recordedAt: recordedAt,
            source: "manual_measure"
        )
        saveCache()
    }

    func reportLines() -> [String] {
        var lines = ["metricSync:"]
        lines.append("connection=\(ble?.linkPhase.rawValue ?? "unknown")")
        lines.append("lastSuccess=\(lastSuccessAt.map { ISO8601DateFormatter().string(from: $0) } ?? "none")")
        lines.append("durationMs=\(lastDurationMs)")
        lines.append("lastError=\(lastError.isEmpty ? "none" : lastError)")
        for metric in ["heart_rate", "spo2", "temperature", "blood_pressure"] {
            let status = statuses[metric]
            lines.append(
                "\(metric) supported=\(status?.supported ?? "unknown") history=\(status?.historyAvailable ?? "unknown") source=\(status?.source ?? "none") records=\(status?.recordCount ?? 0) reason=\(status?.reason ?? "not_synced")"
            )
        }
        return lines
    }

    private func performSync(reason: String) async {
        let started = Date()
        lastError = ""
        defer { lastDurationMs = Int(Date().timeIntervalSince(started) * 1000) }

        guard let auth, let uid = auth.session?.user.id.uuidString else {
            lastError = "signed_out"
            return
        }
        guard let ble, ble.isWatchSessionReady, let health, health.isConnected else {
            lastError = "not_verified"
            loadCache()
            return
        }
        if health.isExclusiveMeasuring {
            lastError = "manual_measure_active"
            return
        }
        if BetaSleepSyncService.shared.isSyncing {
            lastError = "sleep_sync_active"
            return
        }
        guard let tableID = deviceTableID() else {
            lastError = "device_table_missing"
            return
        }
        let deviceKey = ble.pairedDeviceName.isEmpty ? "paired" : "paired"
        _ = deviceKey
        loadCache()
        let peripheralKey = currentDeviceKey()
        guard !peripheralKey.isEmpty else {
            lastError = "device_identity_missing"
            return
        }

        let dayCount = max(1, min(Int(ble.connectedDevice?.saveDays ?? 3), 7))
        var collected: [LatestSample] = []
        collected.append(contentsOf: readHeart(tableID: tableID, dayCount: dayCount))
        collected.append(contentsOf: readBloodPressure(tableID: tableID, dayCount: dayCount))
        collected.append(contentsOf: readOxygen(tableID: tableID, dayCount: dayCount))
        collected.append(contentsOf: readTemperature(tableID: tableID, dayCount: dayCount))

        updateStatuses(from: collected, dayCount: dayCount)
        for sample in collected {
            if let current = latest[sample.metric], current.recordedAt > sample.recordedAt { continue }
            latest[sample.metric] = sample
        }
        // Keep a newer manual measurement if the watch database has nothing newer.
        saveCache(userID: uid, deviceKey: peripheralKey)

        do {
            try await persist(collected, userID: uid, auth: auth)
            lastSuccessAt = Date()
            UserDefaults.standard.set(lastSuccessAt, forKey: successKey(userID: uid, deviceKey: peripheralKey))
        } catch {
            if RequestCancellation.isCancellation(error) {
                lastError = "persist_cancelled"
            } else {
                lastError = "persist_failed"
            }
        }
        _ = reason
    }

    private func readHeart(tableID: String, dayCount: Int) -> [LatestSample] {
        var samples: [LatestSample] = []
        for offset in 0..<dayCount {
            let dateStr = Self.dayString(offset)
            var dict: NSDictionary?
            _ = TFTryObjC {
                dict = VPDataBaseOperation.veepooSDKGetOriginalData(withDate: dateStr, andTableID: tableID) as NSDictionary?
            }
            guard let dict else { continue }
            let dayStart = Self.dayStart(offset)
            for (key, value) in dict {
                let timeKey = String(describing: key)
                guard let date = Self.date(dayStart: dayStart, timeKey: timeKey) else { continue }
                guard let bpm = Self.number(in: value, keys: ["heartValue"]), (30...250).contains(bpm) else { continue }
                samples.append(LatestSample(metric: "heart_rate", value: bpm, secondary: nil, recordedAt: date, source: "sdk_db_original"))
            }
        }
        return samples
    }

    private func readBloodPressure(tableID: String, dayCount: Int) -> [LatestSample] {
        var samples: [LatestSample] = []
        for offset in 0..<dayCount {
            let dateStr = Self.dayString(offset)
            var rows: NSArray?
            _ = TFTryObjC {
                rows = VPDataBaseOperation.veepooSDKGetBloodData(withDate: dateStr, andTableID: tableID) as NSArray?
            }
            guard let rows else { continue }
            let dayStart = Self.dayStart(offset)
            for row in rows {
                guard let dict = row as? NSDictionary else { continue }
                let timeKey = String(describing: dict["Time"] ?? "")
                guard let date = Self.date(dayStart: dayStart, timeKey: timeKey) else { continue }
                let systolic = Self.number(in: dict, keys: ["systolic"]) ?? 0
                let diastolic = Self.number(in: dict, keys: ["diastolic"]) ?? 0
                guard systolic >= 60, systolic <= 250, diastolic >= 30, diastolic <= 180 else { continue }
                samples.append(
                    LatestSample(
                        metric: "blood_pressure",
                        value: systolic,
                        secondary: diastolic,
                        recordedAt: date,
                        source: "sdk_db_blood"
                    )
                )
            }
        }
        return samples
    }

    private func readOxygen(tableID: String, dayCount: Int) -> [LatestSample] {
        var samples: [LatestSample] = []
        for offset in 0..<dayCount {
            let dateStr = Self.dayString(offset)
            var rows: NSArray?
            _ = TFTryObjC {
                rows = VPDataBaseOperation.veepooSDKGetDeviceOxygenData(withDate: dateStr, andTableID: tableID) as NSArray?
            }
            guard let rows else { continue }
            let dayStart = Self.dayStart(offset)
            for row in rows {
                guard let dict = row as? NSDictionary else { continue }
                let timeKey = String(describing: dict["Time"] ?? dict["time"] ?? "")
                guard let date = Self.date(dayStart: dayStart, timeKey: timeKey) else { continue }
                guard let spo2 = Self.number(in: dict, keys: ["OxygenValue", "oxygenValue"]), (70...100).contains(spo2) else { continue }
                samples.append(LatestSample(metric: "spo2", value: spo2, secondary: nil, recordedAt: date, source: "sdk_db_oxygen"))
            }
        }
        return samples
    }

    private func readTemperature(tableID: String, dayCount: Int) -> [LatestSample] {
        var samples: [LatestSample] = []
        let calendar = Calendar.current
        for offset in 0..<dayCount {
            let dateStr = Self.dayString(offset)
            var rows: NSArray?
            _ = TFTryObjC {
                rows = VPDataBaseOperation.veepooSDKGetDeviceTemperatureData(withDate: dateStr, andTableID: tableID) as NSArray?
            }
            guard let rows else { continue }
            let dayStart = Self.dayStart(offset)
            let year = calendar.component(.year, from: dayStart)
            for row in rows {
                guard let dict = row as? NSDictionary else { continue }
                guard let month = Self.intValue(dict["month"]),
                      let day = Self.intValue(dict["day"]),
                      let hour = Self.intValue(dict["hour"]),
                      let minute = Self.intValue(dict["minute"]) else { continue }
                var comps = DateComponents()
                comps.year = year
                comps.month = month
                comps.day = day
                comps.hour = hour
                comps.minute = minute
                guard let date = calendar.date(from: comps) else { continue }
                guard let value = Self.number(in: dict, keys: ["value"]), value > 30, value < 45 else { continue }
                samples.append(LatestSample(metric: "temperature", value: value, secondary: nil, recordedAt: date, source: "sdk_db_temperature"))
            }
        }
        return samples
    }

    private func updateStatuses(from samples: [LatestSample], dayCount: Int) {
        let grouped = Dictionary(grouping: samples, by: \.metric)
        statuses["heart_rate"] = MetricStatus(
            supported: "yes",
            historyAvailable: "sdk_db_only",
            source: grouped["heart_rate"] == nil ? "none" : "sdk_db_original",
            recordCount: grouped["heart_rate"]?.count ?? 0,
            reason: grouped["heart_rate"] == nil ? "no_saved_records_band_read_blocked_by_crash_guard" : "ok"
        )
        statuses["blood_pressure"] = MetricStatus(
            supported: "unknown_until_records",
            historyAvailable: "sdk_db_only",
            source: grouped["blood_pressure"] == nil ? "none" : "sdk_db_blood",
            recordCount: grouped["blood_pressure"]?.count ?? 0,
            reason: grouped["blood_pressure"] == nil ? "no_saved_records_band_read_blocked_by_crash_guard" : "ok"
        )
        statuses["spo2"] = MetricStatus(
            supported: "manual_measure_yes",
            historyAvailable: "sdk_db_read_handler_dropped",
            source: grouped["spo2"] == nil ? "none" : "sdk_db_oxygen",
            recordCount: grouped["spo2"]?.count ?? 0,
            reason: grouped["spo2"] == nil ? "oxygen_day_handler_dropped" : "ok"
        )
        statuses["temperature"] = MetricStatus(
            supported: (ble?.connectedDevice?.temperatureType ?? 0) == 0 ? "no" : "yes",
            historyAvailable: "sdk_db_read_handler_dropped",
            source: grouped["temperature"] == nil ? "none" : "sdk_db_temperature",
            recordCount: grouped["temperature"]?.count ?? 0,
            reason: grouped["temperature"] == nil ? "temperature_day_handler_dropped" : "ok"
        )
        _ = dayCount
    }

    private func persist(_ samples: [LatestSample], userID: String, auth: AuthService) async throws {
        guard !samples.isEmpty else { return }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        // Newest first, cap writes so one sync cannot flood the network.
        let newest = samples.sorted { $0.recordedAt > $1.recordedAt }
        var written = 0
        for sample in newest {
            if written >= 40 { break }
            let start = sample.recordedAt.addingTimeInterval(-30)
            let end = sample.recordedAt.addingTimeInterval(30)
            struct Existing: Decodable { let id: UUID }
            let existing: PostgrestResponse<[Existing]> = try await auth.client
                .from("measurements")
                .select("id")
                .eq("user_id", value: userID)
                .eq("metric", value: sample.metric)
                .gte("recorded_at", value: iso.string(from: start))
                .lte("recorded_at", value: iso.string(from: end))
                .limit(1)
                .execute()
            if !existing.value.isEmpty { continue }
            if sample.metric == "blood_pressure", sample.secondary == nil { continue }

            struct Insert: Encodable {
                let user_id: String
                let metric: String
                let value: Double
                let value_secondary: Double?
                let unit: String
                let recorded_at: String
                let source: String
                let meta: [String: String]
            }
            do {
                try await auth.client
                    .from("measurements")
                    .insert(
                        Insert(
                            user_id: userID,
                            metric: sample.metric,
                            value: sample.value,
                            value_secondary: sample.secondary,
                            unit: Self.unit(for: sample.metric),
                            recorded_at: iso.string(from: sample.recordedAt),
                            source: "device",
                            meta: ["origin": sample.source]
                        )
                    )
                    .execute()
                written += 1
            } catch {
                if RequestCancellation.isCancellation(error) { throw error }
                lastError = "persist_partial"
            }
        }
    }

    private func deviceTableID() -> String? {
        let mac = ble?.connectedDevice?.deviceAddress?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return mac.isEmpty ? nil : mac
    }

    private func currentDeviceKey() -> String {
        guard let peripheral = ble?.connectedDevice?.peripheral else { return "" }
        return peripheral.identifier.uuidString
    }

    private func loadCache() {
        guard let uid = auth?.session?.user.id.uuidString else { return }
        let deviceKey = currentDeviceKey()
        guard !deviceKey.isEmpty,
              let data = UserDefaults.standard.data(forKey: cacheKey(userID: uid, deviceKey: deviceKey)),
              let decoded = try? JSONDecoder().decode([String: LatestSample].self, from: data) else { return }
        latest = decoded
        lastSuccessAt = UserDefaults.standard.object(forKey: successKey(userID: uid, deviceKey: deviceKey)) as? Date
    }

    private func saveCache(userID: String? = nil, deviceKey: String? = nil) {
        guard let uid = userID ?? auth?.session?.user.id.uuidString else { return }
        let keyDevice = deviceKey ?? currentDeviceKey()
        guard !keyDevice.isEmpty, let data = try? JSONEncoder().encode(latest) else { return }
        UserDefaults.standard.set(data, forKey: cacheKey(userID: uid, deviceKey: keyDevice))
    }

    private func cacheKey(userID: String, deviceKey: String) -> String {
        "tamyrflow.metric.latest.\(userID).\(deviceKey)"
    }

    private func successKey(userID: String, deviceKey: String) -> String {
        "tamyrflow.metric.sync.\(userID).\(deviceKey)"
    }

    private static func unit(for metric: String) -> String {
        switch metric {
        case "heart_rate": return "bpm"
        case "spo2": return "%"
        case "temperature": return "celsius"
        case "blood_pressure": return "mmHg"
        default: return ""
        }
    }

    private static func dayString(_ offset: Int) -> String {
        let date = dayStart(offset)
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }

    private static func dayStart(_ offset: Int) -> Date {
        let calendar = Calendar.current
        return calendar.date(byAdding: .day, value: -offset, to: calendar.startOfDay(for: Date()))
            ?? calendar.startOfDay(for: Date())
    }

    private static func date(dayStart: Date, timeKey: String) -> Date? {
        let parts = timeKey.split(separator: ":")
        guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { return nil }
        var comps = Calendar.current.dateComponents([.year, .month, .day], from: dayStart)
        comps.hour = hour
        comps.minute = minute
        return Calendar.current.date(from: comps)
    }

    private static func number(in value: Any, keys: [String]) -> Double? {
        if let number = value as? NSNumber { return number.doubleValue }
        guard let dict = value as? NSDictionary else { return nil }
        for key in keys {
            if let number = dict[key] as? NSNumber { return number.doubleValue }
            if let text = dict[key] as? String, let parsed = Double(text) { return parsed }
        }
        return nil
    }

    private static func intValue(_ value: Any?) -> Int? {
        if let number = value as? NSNumber { return number.intValue }
        if let text = value as? String { return Int(text) }
        return nil
    }
}
#endif
