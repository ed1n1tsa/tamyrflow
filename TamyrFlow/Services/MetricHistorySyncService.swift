#if TAMYRFLOW_BETA
import Auth
import Combine
import Foundation
import Supabase
import VeepooBleSDK

/// Reads saved watch measurements. Does not start a sensor measurement and does not call AllData.
///
/// Two sources:
/// - the manual store on the watch, up to 10 records per type, requested over BLE on every sync;
/// - the SDK database, filled only by AllData (sleep sync or the full check in Settings).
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

    private enum CommandResult: String {
        case data = "Complete"
        case empty = "Empty"
        case timeout = "Timeout"
        case failed = "Failed"
        case skipped = "Skipped"
    }

    private struct ManualRead {
        var result: CommandResult
        var reply = ManualStoreParser.Reply()
        var byteCount = 0
        var durationMs = 0
    }

    private struct DatabaseRead {
        var samples: [LatestSample] = []
        var rows = 0
        var rejected: [String: Int] = [:]
        /// Valid records per day, today first.
        var perDay: [Int] = []
    }

    private struct MetricReport {
        var command: CommandResult
        var commandMs: Int
        var replyBytes: Int
        var replyGroups: [UInt8]
        var manualRecords: Int
        var databaseRows: Int
        var perDay: [Int]
        var newRecords: Int
        var rejected: [String: Int]
        var source: String
        var reason: String
    }

    private static let metrics = ["heart_rate", "temperature", "spo2", "blood_pressure"]
    private static let kinds: [String: ManualStoreParser.Kind] = [
        "heart_rate": .heartRate,
        "temperature": .temperature,
        "spo2": .bloodOxygen,
        "blood_pressure": .bloodPressure
    ]

    @Published private(set) var lastSuccessAt: Date?
    @Published private(set) var latest: [String: LatestSample] = [:]
    @Published private(set) var isReading = false
    private(set) var outcome: WatchHistoryLogic.Outcome?
    /// Valid records found by the last run, from both sources.
    private(set) var recordCount = 0
    private var lastError = ""
    private var lastAttemptAt = Date.distantPast
    /// Published so that an open Settings screen shares the finished report, not the one from before the sync.
    @Published private var durations: [(name: String, ms: Int)] = []
    private var reports: [String: MetricReport] = [:]

    private var syncTask: Task<Void, Never>?
    private var loadedCacheKey = ""
    private weak var ble: BleService?
    private weak var health: VeepooHealthService?
    private weak var auth: AuthService?
    private let staleAfter: TimeInterval = 15 * 60
    /// Connect, launch and home appear almost together and need one read, not three.
    private let forcedInterval: TimeInterval = 20

    func attach(ble: BleService, health: VeepooHealthService, auth: AuthService) {
        self.ble = ble
        self.health = health
        self.auth = auth
        WatchFullSyncService.shared.attach(ble: ble, health: health)
        loadCache()
    }

    /// `baseline` holds the database records that existed before AllData, so the full check can count new ones.
    func sync(reason: String, force: Bool, baseline: Set<String>? = nil) async {
        while let running = syncTask {
            await running.value
            if baseline == nil { return }
        }
        let isUserRequest = baseline != nil || reason.hasSuffix("pull")
        let age = Date().timeIntervalSince(lastAttemptAt)
        if !isUserRequest, age < (force ? forcedInterval : staleAfter) { return }

        let task = Task { await self.performSync(baseline: baseline) }
        syncTask = task
        await task.value
        syncTask = nil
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

    /// Identifies stored records without values, to tell new records from old ones.
    func databaseKeys() -> Set<String> {
        guard let tableID = deviceTableID() else { return [] }
        return Set(Self.metrics.flatMap { readDatabase($0, tableID: tableID).samples }.map(Self.key))
    }

    func reportLines() -> [String] {
        let model = ble?.connectedDevice
        var lines = ["metricSync:"]
        lines.append("connection=\(ble?.linkPhase.rawValue ?? "unknown")")
        lines.append("status=\(isReading ? "Running" : (outcome?.rawValue ?? "not_run"))")
        lines.append("lastSuccess=\(lastSuccessAt.map { ISO8601DateFormatter().string(from: $0) } ?? "none")")
        lines.append("lastError=\(lastError.isEmpty ? "none" : lastError)")
        lines.append("durationMs=\(durations.map(\.ms).reduce(0, +))")
        lines.append("steps=\(durations.isEmpty ? "none" : durations.map { "\($0.name):\($0.ms)" }.joined(separator: ","))")
        lines.append(
            "temperatureType=\(model?.temperatureType ?? 0) oxygenType=\(model?.oxygenType ?? 0) bloodPressureType=\(model?.bloodPressureType ?? 0) stressType=\(model?.stressType ?? 0) fiveProtocolType=\(model?.fiveProtocolType ?? 0) saveDays=\(model?.saveDays ?? 0)"
        )
        for metric in Self.metrics {
            let age = latest[metric].map { "\(Int(Date().timeIntervalSince($0.recordedAt) / 60))" } ?? "none"
            guard let report = reports[metric] else {
                lines.append("\(metric) status=not_synced newestAgeMin=\(age)")
                continue
            }
            let groups = report.replyGroups.isEmpty ? "none" : report.replyGroups.map(String.init).joined(separator: "+")
            lines.append(
                "\(metric) watchStore=\(report.command.rawValue) commandMs=\(report.commandMs) replyBytes=\(report.replyBytes) replyGroups=\(groups) manualRecords=\(report.manualRecords) databaseRows=\(report.databaseRows) databaseValidByDay=\(report.perDay.map(String.init).joined(separator: "/")) newRecords=\(report.newRecords) rejected=\(WatchHistoryLogic.summary(report.rejected)) source=\(report.source) newestAgeMin=\(age) reason=\(report.reason)"
            )
        }
        lines.append("goalProgress=\(GoalProgressStore.lastStatus)")
        return lines
    }

    // MARK: - Sync

    private func performSync(baseline: Set<String>?) async {
        lastAttemptAt = Date()
        lastError = ""
        outcome = .failed
        recordCount = 0
        durations = []
        reports = [:]
        loadCache()

        guard let auth, let uid = auth.session?.user.id.uuidString else {
            lastError = "signed_out"
            return
        }
        guard let ble, ble.isWatchSessionReady, let health, health.isConnected else {
            lastError = "not_verified"
            // Not a read attempt: the next connect must not be throttled by it.
            lastAttemptAt = .distantPast
            return
        }
        guard let tableID = deviceTableID() else {
            lastError = "device_table_missing"
            return
        }
        await health.waitUntilOperationIdle(timeoutSeconds: 5)
        if health.isExclusiveMeasuring || health.operation != .idle {
            lastError = "manual_measure_active"
            return
        }
        guard WatchBleGate.acquire(.metricSync) else {
            lastError = "watch_busy"
            return
        }

        isReading = true
        let known = baseline ?? databaseKeys()
        var reads: [String: ManualRead] = [:]
        var silentCommands = 0
        for metric in Self.metrics {
            guard let kind = Self.kinds[metric] else { continue }
            // The SDK waits 5 s per silent command. Two in a row mean that the watch does not answer this command.
            guard silentCommands < 2, ble.isWatchSessionReady else {
                reads[metric] = ManualRead(result: .skipped)
                continue
            }
            let read = await readManualStore(kind)
            durations.append(("watch_\(metric)", read.durationMs))
            silentCommands = read.result == .timeout ? silentCommands + 1 : 0
            reads[metric] = read
        }
        WatchBleGate.release(.metricSync)

        let databaseStart = Date()
        var collected: [LatestSample] = []
        let seenManual = Set(UserDefaults.standard.stringArray(forKey: seenKey(userID: uid)) ?? [])
        var manualKeys: Set<String> = []
        for metric in Self.metrics {
            let read = reads[metric] ?? ManualRead(result: .skipped)
            let database = readDatabase(metric, tableID: tableID)
            var rejected = database.rejected.merging(read.reply.rejected, uniquingKeysWith: +)
            var manual: [LatestSample] = []
            for record in read.reply.records where record.kind == Self.kinds[metric] {
                let date = Date(timeIntervalSince1970: TimeInterval(record.timestamp))
                guard date <= Date().addingTimeInterval(5 * 60) else {
                    rejected["future_timestamp", default: 0] += 1
                    continue
                }
                manual.append(LatestSample(metric: metric, value: record.value, secondary: record.secondary, recordedAt: date, source: "watch_manual_store"))
            }
            let newManual = manual.filter { !seenManual.contains(Self.key($0)) }.count
            let newStored = database.samples.filter { !known.contains(Self.key($0)) }.count
            manualKeys.formUnion(manual.map(Self.key))
            collected += manual + database.samples

            let source = [manual.isEmpty ? nil : "watch_manual_store", database.samples.isEmpty ? nil : "sdk_database"]
                .compactMap { $0 }
                .joined(separator: "+")
            reports[metric] = MetricReport(
                command: read.result,
                commandMs: read.durationMs,
                replyBytes: read.byteCount,
                replyGroups: read.reply.groupTypes,
                manualRecords: manual.count,
                databaseRows: database.rows,
                perDay: database.perDay,
                newRecords: newManual + newStored,
                rejected: rejected,
                source: source.isEmpty ? "none" : source,
                reason: Self.reason(new: newManual + newStored, valid: manual.count + database.samples.count, rejected: rejected, command: read.result)
            )
        }
        durations.append(("database", Self.elapsed(since: databaseStart)))

        for sample in collected {
            if let current = latest[sample.metric], current.recordedAt >= sample.recordedAt { continue }
            latest[sample.metric] = sample
        }
        saveCache()
        recordCount = collected.count
        isReading = false

        let commandErrors = Self.metrics.compactMap { metric -> String? in
            switch reads[metric]?.result {
            case .timeout, .skipped, nil: return "\(metric)_timeout"
            case .failed: return "\(metric)_failed"
            case .data, .empty: return nil
            }
        }
        outcome = WatchHistoryLogic.overall(
            commandErrors: commandErrors,
            metricsWithRecords: Set(collected.map(\.metric)).count,
            metricCount: Self.metrics.count
        )
        if !commandErrors.isEmpty { lastError = commandErrors.joined(separator: "+") }

        let persistStart = Date()
        do {
            try await persist(collected, userID: uid, auth: auth)
            // The store keeps 10 records per type, so an answered type replaces its previous keys.
            let answered = Self.metrics.filter { [.data, .empty].contains(reads[$0]?.result) }
            let kept = seenManual.filter { key in !answered.contains { key.hasPrefix($0 + "|") } }
            UserDefaults.standard.set(Array(kept.union(manualKeys)), forKey: seenKey(userID: uid))
            if outcome == .complete {
                lastSuccessAt = Date()
                UserDefaults.standard.set(lastSuccessAt, forKey: "tamyrflow.metric.sync.\(loadedCacheKey)")
            }
        } catch {
            lastError = RequestCancellation.isCancellation(error) ? "persist_cancelled" : "persist_failed"
            if outcome == .complete { outcome = .partial }
        }
        durations.append(("persist", Self.elapsed(since: persistStart)))
    }

    private static func reason(new: Int, valid: Int, rejected: [String: Int], command: CommandResult) -> String {
        if new > 0 { return "new_records" }
        if valid > 0 { return "only_known_records" }
        if !rejected.isEmpty { return "all_records_rejected" }
        switch command {
        case .timeout, .skipped: return "watch_did_not_answer"
        case .failed: return "command_failed"
        case .data, .empty: return "no_saved_records"
        }
    }

    // MARK: - Watch store

    /// The SDK calls back with nil both when the store is empty and after its own 5 s timeout,
    /// so the elapsed time tells them apart.
    private func readManualStore(_ kind: ManualStoreParser.Kind) async -> ManualRead {
        let startedAt = Date()
        guard let manager = VPBleCentralManage.sharedBleManager()?.peripheralManage,
              manager.responds(to: NSSelectorFromString("readManualTestDataWithTimestamp:dataType:result:")) else {
            return ManualRead(result: .failed)
        }
        return await withCheckedContinuation { (continuation: CheckedContinuation<ManualRead, Never>) in
            var resumed = false
            let finish: (ManualRead) -> Void = { read in
                guard !resumed else { return }
                resumed = true
                var read = read
                read.durationMs = Self.elapsed(since: startedAt)
                continuation.resume(returning: read)
            }
            let started = TFTryObjC {
                manager.readManualTestData(withTimestamp: 0, dataType: VPManualTestDataType(rawValue: kind.requestMask)) { model in
                    Task { @MainActor in
                        guard let model else {
                            finish(ManualRead(result: Self.elapsed(since: startedAt) >= 4_000 ? .timeout : .empty))
                            return
                        }
                        guard let data = Self.replyData(of: model) else {
                            finish(ManualRead(result: .failed))
                            return
                        }
                        let reply = ManualStoreParser.parse(data)
                        finish(ManualRead(result: reply.records.isEmpty ? .empty : .data, reply: reply, byteCount: data.count))
                    }
                }
            }
            guard started else {
                finish(ManualRead(result: .failed))
                return
            }
            Task {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                finish(ManualRead(result: .timeout))
            }
        }
    }

    /// The linked SDK keeps the whole reply in `sourceData` but exposes only blood pressure from it.
    private static func replyData(of model: VPManualTestDataModel) -> Data? {
        guard model.responds(to: NSSelectorFromString("sourceData")) else { return nil }
        var data: Data?
        _ = TFTryObjC { data = model.value(forKey: "sourceData") as? Data }
        return data
    }

    // MARK: - SDK database

    private func readDatabase(_ metric: String, tableID: String) -> DatabaseRead {
        var read = DatabaseRead()
        let dayCount = max(1, min(Int(ble?.connectedDevice?.saveDays ?? 3), 7))
        for offset in 0..<dayCount {
            let before = read.samples.count
            let day = Self.dayString(offset)
            let dayStart = Self.dayStart(offset)
            switch metric {
            case "heart_rate":
                var rows: NSDictionary?
                _ = TFTryObjC { rows = VPDataBaseOperation.veepooSDKGetOriginalData(withDate: day, andTableID: tableID) as NSDictionary? }
                for (key, value) in rows ?? [:] {
                    read.rows += 1
                    addHeartBlock(value, time: String(describing: key), dayStart: dayStart, to: &read)
                }
            case "blood_pressure":
                for row in Self.rows({ VPDataBaseOperation.veepooSDKGetBloodData(withDate: day, andTableID: tableID) as NSArray? }) {
                    read.rows += 1
                    let systolic = Self.number(in: row, keys: ["systolic"]) ?? 0
                    let diastolic = Self.number(in: row, keys: ["diastolic"]) ?? 0
                    let valid = MetricRange.systolic.contains(systolic) && MetricRange.diastolic.contains(diastolic)
                    add(valid ? systolic : nil, secondary: diastolic, metric: metric, date: Self.date(dayStart: dayStart, timeKey: Self.text(row["Time"])), to: &read)
                }
            case "spo2":
                for row in Self.rows({ VPDataBaseOperation.veepooSDKGetDeviceOxygenData(withDate: day, andTableID: tableID) as NSArray? }) {
                    read.rows += 1
                    let value = Self.number(in: row, keys: ["OxygenValue", "oxygenValue"]) ?? 0
                    let time = Self.text(row["Time"] ?? row["time"])
                    add(MetricRange.oxygen.contains(value) ? value : nil, secondary: nil, metric: metric, date: Self.date(dayStart: dayStart, timeKey: time), to: &read)
                }
            case "temperature":
                for row in Self.rows({ VPDataBaseOperation.veepooSDKGetDeviceTemperatureData(withDate: day, andTableID: tableID) as NSArray? }) {
                    read.rows += 1
                    let value = Self.number(in: row, keys: ["value"]) ?? 0
                    let time = "\(Self.text(row["hour"])):\(Self.text(row["minute"]))"
                    add(MetricRange.temperature.contains(value) ? value : nil, secondary: nil, metric: metric, date: Self.date(dayStart: dayStart, timeKey: time), to: &read)
                }
            default:
                break
            }
            read.perDay.append(read.samples.count - before)
        }
        return read
    }

    private func addHeartBlock(_ value: Any, time: String, dayStart: Date, to read: inout DatabaseRead) {
        guard let start = Self.date(dayStart: dayStart, timeKey: time) else {
            read.rejected["bad_time", default: 0] += 1
            return
        }
        guard let block = value as? NSDictionary else {
            read.rejected["bad_row", default: 0] += 1
            return
        }
        let readings = WatchHistoryLogic.heartReadings(
            heartValue: Self.number(in: block, keys: ["heartValue"]),
            ecgs: Self.numbers(block["ecgs"]),
            ppgs: Self.numbers(block["ppgs"])
        )
        if readings.isEmpty { read.rejected["no_pulse_in_block", default: 0] += 1 }
        for reading in readings {
            add(reading.bpm, secondary: nil, metric: "heart_rate", date: start.addingTimeInterval(Double(reading.minute) * 60), to: &read)
        }
    }

    private func add(_ value: Double?, secondary: Double?, metric: String, date: Date?, to read: inout DatabaseRead) {
        guard let date else {
            read.rejected["bad_time", default: 0] += 1
            return
        }
        guard let value else {
            read.rejected["empty_or_out_of_range", default: 0] += 1
            return
        }
        guard date <= Date().addingTimeInterval(5 * 60) else {
            read.rejected["future_timestamp", default: 0] += 1
            return
        }
        read.samples.append(LatestSample(metric: metric, value: value, secondary: secondary, recordedAt: date, source: "sdk_database"))
    }

    // MARK: - Supabase

    /// Writes the 10 newest records per metric. One lookup and one insert replace a request per record.
    private func persist(_ samples: [LatestSample], userID: String, auth: AuthService) async throws {
        struct Existing: Decodable { let recorded_at: String }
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
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        var inserts: [Insert] = []
        for (metric, group) in Dictionary(grouping: samples, by: \.metric) {
            let newest = group.sorted { $0.recordedAt > $1.recordedAt }.prefix(10)
            guard let first = newest.last?.recordedAt, let last = newest.first?.recordedAt else { continue }
            let response: PostgrestResponse<[Existing]> = try await auth.client
                .from("measurements")
                .select("recorded_at")
                .eq("user_id", value: userID)
                .eq("metric", value: metric)
                .gte("recorded_at", value: iso.string(from: first.addingTimeInterval(-30)))
                .lte("recorded_at", value: iso.string(from: last.addingTimeInterval(30)))
                .execute()
            var stored = response.value.compactMap { IndicatorsService.parseTimestamp($0.recorded_at) }
            for sample in newest {
                if stored.contains(where: { abs($0.timeIntervalSince(sample.recordedAt)) <= 30 }) { continue }
                stored.append(sample.recordedAt)
                inserts.append(
                    Insert(
                        user_id: userID,
                        metric: metric,
                        value: sample.value,
                        value_secondary: sample.secondary,
                        unit: Self.unit(for: metric),
                        recorded_at: iso.string(from: sample.recordedAt),
                        source: "device",
                        meta: ["origin": sample.source]
                    )
                )
            }
        }
        guard !inserts.isEmpty else { return }
        try await auth.client.from("measurements").insert(inserts).execute()
    }

    // MARK: - Cache

    private func deviceTableID() -> String? {
        let mac = ble?.connectedDevice?.deviceAddress?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return mac.isEmpty ? nil : mac
    }

    /// The saved pairing gives the key before the watch connects, so the last values show at once.
    private func cacheKey() -> String? {
        guard let uid = auth?.session?.user.id.uuidString else { return nil }
        let device = ble?.connectedDevice?.peripheral?.identifier.uuidString ?? WatchPairingStore.load(userID: uid)?.peripheralUUID
        guard let device, !device.isEmpty else { return nil }
        return "\(uid).\(device)"
    }

    private func seenKey(userID: String) -> String { "tamyrflow.metric.seen.\(userID)" }

    func loadCache() {
        let key = cacheKey() ?? ""
        guard key != loadedCacheKey else { return }
        loadedCacheKey = key
        latest = [:]
        lastSuccessAt = nil
        guard !key.isEmpty else { return }
        lastSuccessAt = UserDefaults.standard.object(forKey: "tamyrflow.metric.sync.\(key)") as? Date
        if let data = UserDefaults.standard.data(forKey: "tamyrflow.metric.latest.\(key)"),
           let decoded = try? JSONDecoder().decode([String: LatestSample].self, from: data) {
            latest = decoded
        }
    }

    private func saveCache() {
        guard let key = cacheKey(), let data = try? JSONEncoder().encode(latest) else { return }
        UserDefaults.standard.set(data, forKey: "tamyrflow.metric.latest.\(key)")
    }

    // MARK: - Helpers

    private static func key(_ sample: LatestSample) -> String {
        "\(sample.metric)|\(Int(sample.recordedAt.timeIntervalSince1970))"
    }

    private static func elapsed(since date: Date) -> Int { Int(Date().timeIntervalSince(date) * 1000) }

    private static func rows(_ query: () -> NSArray?) -> [NSDictionary] {
        var result: NSArray?
        _ = TFTryObjC { result = query() }
        return result?.compactMap { $0 as? NSDictionary } ?? []
    }

    private static func text(_ value: Any?) -> String { value.map { String(describing: $0) } ?? "" }

    private static func numbers(_ value: Any?) -> [Double] {
        (value as? NSArray)?.map { number(in: $0, keys: []) ?? (($0 as? String).flatMap(Double.init) ?? 0) } ?? []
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
}
#endif
