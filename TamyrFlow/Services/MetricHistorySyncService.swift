#if TAMYRFLOW_BETA
import Auth
import Combine
import Foundation
import Supabase
import VeepooBleSDK

/// Beta history sync. Does not start a sensor measurement and does not call AllData.
/// Manual heart rate and blood pressure are requested with `readManualTestData`.
/// Oxygen and temperature history use the dedicated Manage commands, and only
/// while the crash-guard metric gate is open after a controlled Beta check.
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
        var historyReadSupported: String
        var bandCommandExecuted: String
        var callbackReceived: String
        var callbackBlockedByGuard: String
        var recordsBefore: Int
        var recordsAfter: Int
        var source: String
        var reason: String
        var lastError: String
    }

    @Published private(set) var lastSuccessAt: Date?
    @Published private(set) var lastDurationMs: Int = 0
    @Published private(set) var lastError: String = ""
    @Published private(set) var statuses: [String: MetricStatus] = [:]
    @Published private(set) var latest: [String: LatestSample] = [:]
    @Published private(set) var isReading = false
    @Published private(set) var controlledReadConfirmed = false

    private var syncTask: Task<Void, Never>?
    private weak var ble: BleService?
    private weak var health: VeepooHealthService?
    private weak var auth: AuthService?
    private let staleAfter: TimeInterval = 15 * 60
    private let confirmedKey = "tamyrflow.metric.history.controlledConfirmed"

    func attach(ble: BleService, health: VeepooHealthService, auth: AuthService) {
        self.ble = ble
        self.health = health
        self.auth = auth
        controlledReadConfirmed = UserDefaults.standard.bool(forKey: confirmedKey)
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
        let task = Task { await self.performSync(reason: reason, allowGatedHistory: self.controlledReadConfirmed) }
        syncTask = task
        await task.value
        if syncTask == task { syncTask = nil }
    }

    /// Explicit Beta check. Opens oxygen and temperature handlers only for this read.
    func runControlledHistoryRead() async {
        if let syncTask {
            await syncTask.value
        }
        let task = Task { await self.performSync(reason: "controlled_check", allowGatedHistory: true) }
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
        lines.append("controlledReadConfirmed=\(controlledReadConfirmed ? "yes" : "no")")
        lines.append("temperatureType=\(ble?.connectedDevice?.temperatureType ?? 0)")
        lines.append("oxygenType=\(ble?.connectedDevice?.oxygenType ?? 0)")
        lines.append("handlerSignatures=\(TFMetricHistoryHandlerSignaturesMatch() ? "one_object" : "mismatch")")
        lines.append("guardDropCount=\(TFDroppedDayDumpCount())")
        let dropped = TFLastDroppedDayDumpName() ?? ""
        lines.append("lastDroppedHandler=\(dropped.isEmpty ? "none" : dropped)")
        for metric in ["heart_rate", "temperature", "spo2", "blood_pressure"] {
            let status = statuses[metric]
            lines.append(
                "\(metric) supported=\(status?.supported ?? "unknown") historyRead=\(status?.historyReadSupported ?? "unknown") bandCommand=\(status?.bandCommandExecuted ?? "no") callback=\(status?.callbackReceived ?? "no") guardBlocked=\(status?.callbackBlockedByGuard ?? "no") recordsBefore=\(status?.recordsBefore ?? 0) recordsAfter=\(status?.recordsAfter ?? 0) source=\(status?.source ?? "none") reason=\(status?.reason ?? "not_synced") error=\(status?.lastError ?? "none")"
            )
        }
        return lines
    }

    private struct BandTrace {
        var executed = false
        var callback = false
        var blocked = false
        var error = "none"
        var records = 0
    }

    private func performSync(reason: String, allowGatedHistory: Bool) async {
        let started = Date()
        lastError = ""
        isReading = true
        defer {
            isReading = false
            lastDurationMs = Int(Date().timeIntervalSince(started) * 1000)
            TFEndControlledMetricHistoryRead()
        }

        guard let auth, let uid = auth.session?.user.id.uuidString else {
            lastError = "signed_out"
            return
        }
        guard let ble, ble.isWatchSessionReady, let health, health.isConnected else {
            lastError = "not_verified"
            loadCache()
            return
        }
        if health.isExclusiveMeasuring || health.operation != .idle {
            lastError = "watch_busy"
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
        loadCache()
        let peripheralKey = currentDeviceKey()
        guard !peripheralKey.isEmpty else {
            lastError = "device_identity_missing"
            return
        }

        let dayCount = max(1, min(Int(ble.connectedDevice?.saveDays ?? 3), 7))
        let beforeHeart = readHeart(tableID: tableID, dayCount: dayCount).count
        let beforeBP = readBloodPressure(tableID: tableID, dayCount: dayCount).count
        let beforeOxygen = readOxygen(tableID: tableID, dayCount: dayCount).count
        let beforeTemp = readTemperature(tableID: tableID, dayCount: dayCount).count

        var heartTrace = BandTrace()
        var bpTrace = BandTrace()
        var oxygenTrace = BandTrace()
        var tempTrace = BandTrace()
        var manualSamples: [LatestSample] = []

        let heartRead = await readManualStore(dataTypeRaw: 1 << 1, timeoutSeconds: 12)
        heartTrace.executed = heartRead.executed
        heartTrace.callback = heartRead.callback
        heartTrace.error = heartRead.error
        manualSamples.append(contentsOf: heartRead.samples.filter { $0.metric == "heart_rate" })
        heartTrace.records = heartRead.samples.filter { $0.metric == "heart_rate" }.count

        let bpRead = await readManualStore(dataTypeRaw: 1 << 0, timeoutSeconds: 12)
        bpTrace.executed = bpRead.executed
        bpTrace.callback = bpRead.callback
        bpTrace.error = bpRead.error
        manualSamples.append(contentsOf: bpRead.samples.filter { $0.metric == "blood_pressure" })
        bpTrace.records = bpRead.samples.filter { $0.metric == "blood_pressure" }.count
        // A manual blood-pressure record can also carry the heart rate measured with it.
        let heartsFromBP = bpRead.samples.filter { $0.metric == "heart_rate" }
        if !heartsFromBP.isEmpty {
            manualSamples.append(contentsOf: heartsFromBP)
            heartTrace.records += heartsFromBP.count
        }

        let dropsBeforeGate = TFDroppedDayDumpCount()
        if allowGatedHistory {
            if TFBeginControlledMetricHistoryRead() {
                oxygenTrace = await readOxygenFromWatch()
                tempTrace = await readTemperatureFromWatch()
                TFEndControlledMetricHistoryRead()
            } else {
                oxygenTrace.error = "handler_signature_or_original_missing"
                tempTrace.error = "handler_signature_or_original_missing"
                lastError = "metric_gate_refused"
            }
        } else {
            oxygenTrace.error = "awaiting_controlled_check"
            tempTrace.error = "awaiting_controlled_check"
        }
        let dropsAfter = TFDroppedDayDumpCount()
        if dropsAfter > dropsBeforeGate {
            let dropped = TFLastDroppedDayDumpName() ?? ""
            if dropped.contains("Oxygen") { oxygenTrace.blocked = true }
            if dropped.contains("Temperature") { tempTrace.blocked = true }
            if dropped.contains("FiveMinute") || dropped.contains("Daily") {
                heartTrace.blocked = true
                bpTrace.blocked = true
            }
        }

        let dbHeart = readHeart(tableID: tableID, dayCount: dayCount)
        let dbBP = readBloodPressure(tableID: tableID, dayCount: dayCount)
        let dbOxygen = readOxygen(tableID: tableID, dayCount: dayCount)
        let dbTemp = readTemperature(tableID: tableID, dayCount: dayCount)
        var collected = manualSamples
        collected.append(contentsOf: dbHeart)
        collected.append(contentsOf: dbBP)
        collected.append(contentsOf: dbOxygen)
        collected.append(contentsOf: dbTemp)

        let afterHeart = dbHeart.count
        let afterBP = dbBP.count
        let afterOxygen = dbOxygen.count
        let afterTemp = dbTemp.count

        updateStatuses(
            heart: heartTrace,
            bloodPressure: bpTrace,
            oxygen: oxygenTrace,
            temperature: tempTrace,
            before: (beforeHeart, beforeBP, beforeOxygen, beforeTemp),
            after: (afterHeart, afterBP, afterOxygen, afterTemp),
            allowGatedHistory: allowGatedHistory
        )

        for sample in collected {
            if let current = latest[sample.metric], current.recordedAt > sample.recordedAt { continue }
            latest[sample.metric] = sample
        }
        saveCache(userID: uid, deviceKey: peripheralKey)

        if reason == "controlled_check",
           oxygenTrace.error != "handler_signature_or_original_missing",
           tempTrace.error != "handler_signature_or_original_missing",
           !oxygenTrace.blocked,
           !tempTrace.blocked,
           oxygenTrace.error != "timeout",
           tempTrace.error != "timeout",
           ble.isWatchSessionReady {
            controlledReadConfirmed = true
            UserDefaults.standard.set(true, forKey: confirmedKey)
        }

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

    private struct ManualRead {
        var executed = false
        var callback = false
        var error = "none"
        var samples: [LatestSample] = []
    }

    private func readManualStore(dataTypeRaw: UInt, timeoutSeconds: UInt64) async -> ManualRead {
        guard let manager = VPBleCentralManage.sharedBleManager()?.peripheralManage else {
            return ManualRead(error: "manager_missing")
        }
        guard manager.responds(to: NSSelectorFromString("readManualTestDataWithTimestamp:dataType:result:")) else {
            return ManualRead(error: "manual_selector_missing")
        }
        let dataType = VPManualTestDataType(rawValue: dataTypeRaw)
        return await withCheckedContinuation { continuation in
            var resumed = false
            let finish: (ManualRead) -> Void = { result in
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: result)
            }
            var read = ManualRead(executed: true)
            let started = TFTryObjC {
                manager.readManualTestData(withTimestamp: 0, dataType: dataType) { model in
                    Task { @MainActor in
                        read.callback = true
                        read.samples = Self.samples(fromManual: model)
                        finish(read)
                    }
                }
            }
            if !started {
                finish(ManualRead(executed: true, error: "manual_exception"))
                return
            }
            Task {
                try? await Task.sleep(nanoseconds: timeoutSeconds * 1_000_000_000)
                var timed = read
                if !timed.callback { timed.error = "timeout" }
                finish(timed)
            }
        }
    }

    private static func samples(fromManual model: VPManualTestDataModel?) -> [LatestSample] {
        guard let model else { return [] }
        let rows: [VPManualBloodPressureModel]
        if let typed = model.bloodPressureArr as? [VPManualBloodPressureModel] {
            rows = typed
        } else if let array = model.bloodPressureArr as NSArray? {
            rows = array.compactMap { $0 as? VPManualBloodPressureModel }
        } else {
            rows = []
        }
        var samples: [LatestSample] = []
        for row in rows {
            let date = Date(timeIntervalSince1970: TimeInterval(row.timestamp))
            let heart = Double(row.heart)
            if (30...250).contains(heart) {
                samples.append(LatestSample(metric: "heart_rate", value: heart, secondary: nil, recordedAt: date, source: "watch_manual_store"))
            }
            let systolic = Double(row.h_bp)
            let diastolic = Double(row.l_bp)
            if systolic >= 60, systolic <= 250, diastolic >= 30, diastolic <= 180 {
                samples.append(LatestSample(metric: "blood_pressure", value: systolic, secondary: diastolic, recordedAt: date, source: "watch_manual_store"))
            }
        }
        return samples
    }

    private func readOxygenFromWatch() async -> BandTrace {
        let oxygenType = ble?.connectedDevice?.oxygenType ?? 0
        guard oxygenType != 0 else {
            return BandTrace(error: "oxygen_unsupported")
        }
        guard let manager = VPBleCentralManage.sharedBleManager()?.peripheralManage as? VPPeripheralManage else {
            return BandTrace(error: "manager_missing")
        }
        return await waitForReadState(timeoutSeconds: 45, label: "oxygen") { finish in
            manager.veepooSdkStartReadDeviceOxygenData { state, _, _, _ in
                Task { @MainActor in
                    finish(state.rawValue)
                }
            }
        }
    }

    private func readTemperatureFromWatch() async -> BandTrace {
        let temperatureType = ble?.connectedDevice?.temperatureType ?? 0
        if temperatureType == 0 {
            return BandTrace(error: "temperature_unsupported")
        }
        if temperatureType == 5 {
            // Header and the Manage implementation compare temperatureType with 5.
            // Dedicated temperature read is not used. AllData is not started here.
            return BandTrace(error: "temperature_type_5_requires_alldata")
        }
        guard let manager = VPBleCentralManage.sharedBleManager()?.peripheralManage as? VPPeripheralManage else {
            return BandTrace(error: "manager_missing")
        }
        return await waitForReadState(timeoutSeconds: 45, label: "temperature") { finish in
            manager.veepooSdkStartReadDeviceTemperatureData { state, _, _, _ in
                Task { @MainActor in
                    finish(state.rawValue)
                }
            }
        }
    }

    private func waitForReadState(
        timeoutSeconds: UInt64,
        label: String,
        start: (@escaping (Int) -> Void) -> Void
    ) async -> BandTrace {
        await withCheckedContinuation { continuation in
            var resumed = false
            var trace = BandTrace(executed: true)
            let finish: (BandTrace) -> Void = { result in
                guard !resumed else { return }
                resumed = true
                continuation.resume(returning: result)
            }
            let started = TFTryObjC {
                start { raw in
                    if raw == 2 {
                        trace.callback = true
                        finish(trace)
                    } else if raw == 3 {
                        trace.callback = true
                        trace.error = "\(label)_invalid"
                        finish(trace)
                    }
                }
            }
            if !started {
                finish(BandTrace(executed: true, error: "\(label)_exception"))
                return
            }
            Task {
                try? await Task.sleep(nanoseconds: timeoutSeconds * 1_000_000_000)
                var timed = trace
                if !timed.callback { timed.error = "timeout" }
                finish(timed)
            }
        }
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

    private func updateStatuses(
        heart: BandTrace,
        bloodPressure: BandTrace,
        oxygen: BandTrace,
        temperature: BandTrace,
        before: (Int, Int, Int, Int),
        after: (Int, Int, Int, Int),
        allowGatedHistory: Bool
    ) {
        let temperatureType = ble?.connectedDevice?.temperatureType ?? 0
        let oxygenType = ble?.connectedDevice?.oxygenType ?? 0
        statuses["heart_rate"] = status(
            supported: "yes",
            history: "manual_store_yes_basic_day_command_stub",
            trace: heart,
            before: before.0,
            after: after.0,
            emptyReason: heart.callback ? "manual_store_empty_five_minute_not_requested" : "manual_store_no_callback"
        )
        statuses["blood_pressure"] = status(
            supported: "unknown_until_records",
            history: "manual_store_yes_basic_day_command_stub",
            trace: bloodPressure,
            before: before.1,
            after: after.1,
            emptyReason: bloodPressure.callback ? "manual_store_empty_five_minute_not_requested" : "manual_store_no_callback"
        )
        statuses["spo2"] = status(
            supported: oxygenType == 0 ? "no" : "yes",
            history: "dedicated_oxygen_command",
            trace: oxygen,
            before: before.2,
            after: after.2,
            emptyReason: allowGatedHistory ? (oxygen.callback ? "no_saved_records" : oxygen.error) : "awaiting_controlled_check"
        )
        statuses["temperature"] = status(
            supported: temperatureType == 0 ? "no" : "yes",
            history: temperatureType == 5 ? "type_5_alldata_not_started" : "dedicated_temperature_command",
            trace: temperature,
            before: before.3,
            after: after.3,
            emptyReason: allowGatedHistory ? (temperature.callback ? "no_saved_records" : temperature.error) : "awaiting_controlled_check"
        )
    }

    private func status(
        supported: String,
        history: String,
        trace: BandTrace,
        before: Int,
        after: Int,
        emptyReason: String
    ) -> MetricStatus {
        let source: String
        if after > 0 {
            source = "watch_or_sdk_db"
        } else {
            source = "none"
        }
        let reason: String
        if after > 0 {
            reason = "ok"
        } else if trace.blocked {
            reason = "callback_blocked_by_crash_guard"
        } else {
            reason = emptyReason
        }
        return MetricStatus(
            supported: supported,
            historyReadSupported: history,
            bandCommandExecuted: trace.executed ? "yes" : "no",
            callbackReceived: trace.callback ? "yes" : "no",
            callbackBlockedByGuard: trace.blocked ? "yes" : "no",
            recordsBefore: before,
            recordsAfter: after,
            source: source,
            reason: reason,
            lastError: trace.error
        )
    }

    private func persist(_ samples: [LatestSample], userID: String, auth: AuthService) async throws {
        guard !samples.isEmpty else { return }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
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
