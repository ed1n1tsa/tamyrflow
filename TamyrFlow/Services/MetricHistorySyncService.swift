#if TAMYRFLOW_BETA
import Auth
import Combine
import Foundation
import Supabase
import VeepooBleSDK

/// Watch history already received by the SDK: reads its database, keeps the newest values on the phone
/// and uploads records to the account. Sends nothing to the watch; `WatchFullSyncService` does that.
///
/// The daily history holds what the watch saved every few minutes. The SDK marks all of it as not manual,
/// so these records are never labelled as manual measurements.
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

    struct ActivitySnapshot: Codable, Equatable {
        var day: Date
        var steps: Int?
        var caloriesKcal: Double?
        var distanceKm: Double?
    }

    enum CloudStatus: String {
        case notRun = "not_run"
        case uploaded = "ok"
        case failed = "failed"
        case cancelled = "cancelled"
    }

    private struct DatabaseRead {
        var samples: [LatestSample] = []
        var rows = 0
        var rejected: [String: Int] = [:]
        /// Valid records per day, today first.
        var perDay: [Int] = []
        var blocksWithoutPulse: [Date] = []
        /// Names of the fields present in the pulse blocks, without values.
        var fields: Set<String> = []
    }

    private struct MetricReport {
        var rows: Int
        var perDay: [Int]
        var newRecords: Int
        var rejected: [String: Int]
        var recentTimes: String
        var usualInterval: Int?
        var reason: String
    }

    private static let metrics = ["heart_rate", "temperature", "spo2", "blood_pressure"]

    @Published private(set) var latest: [String: LatestSample] = [:]
    @Published private var activity: ActivitySnapshot?
    /// Metrics with at least one valid record after the last read.
    private(set) var metricsWithRecords = 0
    private(set) var cloudStatus = CloudStatus.notRun
    /// Rows inserted by the last upload, by metric.
    private(set) var uploaded: [String: Int] = [:]
    private var reports: [String: MetricReport] = [:]
    private var pulseBlocks = "not_read"
    private var collected: [LatestSample] = []
    private var loadedCacheKey = ""
    private weak var ble: BleService?
    private weak var auth: AuthService?

    static var metricCount: Int { metrics.count }

    /// Yesterday's total must not look like today's.
    var todayActivity: ActivitySnapshot? {
        activity.flatMap { Calendar.current.isDateInToday($0.day) ? $0 : nil }
    }

    func attach(ble: BleService, auth: AuthService) {
        self.ble = ble
        self.auth = auth
        loadCache()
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

    func noteActivity(_ totals: VeepooHealthService.BandDayTotals) {
        guard totals.steps != nil || totals.caloriesKcal != nil else { return }
        let snapshot = ActivitySnapshot(
            day: Calendar.current.startOfDay(for: Date()),
            steps: totals.steps,
            caloriesKcal: totals.caloriesKcal,
            distanceKm: totals.distanceKm
        )
        guard snapshot != activity else { return }
        activity = snapshot
        save(snapshot, as: "activity")
    }

    func reportLines() -> [String] {
        let model = ble?.connectedDevice
        var lines = ["metrics:"]
        lines.append(
            "temperatureType=\(model?.temperatureType ?? 0) oxygenType=\(model?.oxygenType ?? 0) bloodPressureType=\(model?.bloodPressureType ?? 0) fiveProtocolType=\(model?.fiveProtocolType ?? 0) saveDays=\(model?.saveDays ?? 0)"
        )
        for metric in Self.metrics {
            let age = latest[metric].map { "\(Int(Date().timeIntervalSince($0.recordedAt) / 60))" } ?? "none"
            guard let report = reports[metric] else {
                lines.append("\(metric) status=not_read newestAgeMin=\(age)")
                continue
            }
            lines.append(
                "\(metric) source=daily_history rows=\(report.rows) validByDay=\(report.perDay.map(String.init).joined(separator: "/")) newRecords=\(report.newRecords) rejected=\(WatchHistoryLogic.summary(report.rejected)) recentTimes=\(report.recentTimes) usualIntervalMin=\(report.usualInterval.map(String.init) ?? "unknown") shownFrom=\(latest[metric]?.source ?? "none") newestAgeMin=\(age) uploaded=\(uploaded[metric] ?? 0) reason=\(report.reason)"
            )
        }
        lines.append("pulseBlocks \(pulseBlocks)")
        lines.append("goalProgress=\(GoalProgressStore.lastStatus)")
        return lines
    }

    // MARK: - Read and upload

    /// `known` holds the records that existed before AllData.
    func readDatabase(known: Set<String>) {
        loadCache()
        reports = [:]
        collected = []
        metricsWithRecords = 0
        guard let tableID = deviceTableID() else { return }
        var emptyBlocks: [Date] = []
        var fields: Set<String> = []
        for metric in Self.metrics {
            let read = readDatabase(metric, tableID: tableID)
            emptyBlocks += read.blocksWithoutPulse
            fields.formUnion(read.fields)
            let new = read.samples.filter { !known.contains(Self.key($0)) }.count
            let newest = read.samples.sorted { $0.recordedAt > $1.recordedAt }
            collected += read.samples
            if !newest.isEmpty { metricsWithRecords += 1 }
            reports[metric] = MetricReport(
                rows: read.rows,
                perDay: read.perDay,
                newRecords: new,
                rejected: read.rejected,
                recentTimes: newest.isEmpty ? "none" : newest.prefix(3).map { Self.clock($0.recordedAt) }.joined(separator: "/"),
                usualInterval: WatchHistoryLogic.usualInterval(newest.map(\.recordedAt)),
                reason: new > 0 ? "new_records" : (newest.isEmpty ? (read.rejected.isEmpty ? "no_saved_records" : "all_records_rejected") : "only_known_records")
            )
            if let sample = newest.first, sample.recordedAt > (latest[metric]?.recordedAt ?? .distantPast) {
                latest[metric] = sample
            }
        }
        let otherReadings = collected.filter { $0.metric == "spo2" || $0.metric == "blood_pressure" }.map(\.recordedAt)
        pulseBlocks = "withoutPulse=\(emptyBlocks.count) ofThemWithOxygenOrPressure=\(WatchHistoryLogic.blocksWithOtherReadings(emptyBlocks, readings: otherReadings)) fields=\(fields.isEmpty ? "none" : fields.sorted().joined(separator: "/"))"
        saveCache()
    }

    /// A failure leaves the values on the phone. The next sync offers the same records again.
    func upload() async {
        uploaded = [:]
        guard let auth, let uid = auth.session?.user.id.uuidString, !collected.isEmpty else {
            cloudStatus = .notRun
            return
        }
        do {
            try await persist(collected, userID: uid, auth: auth)
            cloudStatus = .uploaded
        } catch {
            cloudStatus = RequestCancellation.isCancellation(error) ? .cancelled : .failed
        }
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
        let heartValue = Self.number(in: block, keys: ["heartValue"])
        let ecgs = Self.numbers(block["ecgs"])
        let ppgs = Self.numbers(block["ppgs"])
        read.fields.formUnion(block.allKeys.map { String(describing: $0) })
        let readings = WatchHistoryLogic.heartReadings(heartValue: heartValue, ecgs: ecgs, ppgs: ppgs)
        if readings.isEmpty {
            read.blocksWithoutPulse.append(start)
            read.rejected[WatchHistoryLogic.pulseBlock(heartValue: heartValue, ecgs: ecgs, ppgs: ppgs).rawValue, default: 0] += 1
        }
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

    /// Uploads records newer than the last uploaded one. One lookup and one insert per metric.
    ///
    /// The window reaches back an hour because the watch can complete a block after a newer one was sent.
    /// Records already stored are found by time, so a repeated upload inserts nothing.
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
        let markKey = "uploadedThrough"
        let cacheKeyAtStart = loadedCacheKey
        var marks: [String: Date] = load(markKey) ?? [:]

        for metric in Self.metrics {
            let from = marks[metric]?.addingTimeInterval(-60 * 60) ?? .distantPast
            let candidates = samples
                .filter { $0.metric == metric && $0.recordedAt > from }
                .sorted { $0.recordedAt > $1.recordedAt }
                .prefix(200)
            guard let newest = candidates.first?.recordedAt, let oldest = candidates.last?.recordedAt else { continue }
            let rows: [Existing] = try await PagedQuery.rows { first, last in
                let response: PostgrestResponse<[Existing]> = try await auth.client
                    .from("measurements")
                    .select("recorded_at")
                    .eq("user_id", value: userID)
                    .eq("metric", value: metric)
                    .gte("recorded_at", value: iso.string(from: oldest.addingTimeInterval(-30)))
                    .lte("recorded_at", value: iso.string(from: newest.addingTimeInterval(30)))
                    .order("recorded_at", ascending: false)
                    .order("id", ascending: false)
                    .range(from: first, to: last)
                    .execute()
                return response.value
            }
            let stored = rows.compactMap { IndicatorsService.parseTimestamp($0.recorded_at) }
            let missing = Set(WatchHistoryLogic.missing(candidates.map(\.recordedAt), stored: stored))
            var added: Set<Date> = []
            let inserts = candidates
                .filter { missing.contains($0.recordedAt) && added.insert($0.recordedAt).inserted }
                .map { sample in
                    Insert(
                        user_id: userID,
                        metric: metric,
                        value: sample.value,
                        value_secondary: sample.secondary,
                        unit: Self.unit(for: metric),
                        recorded_at: iso.string(from: sample.recordedAt),
                        source: "device",
                        meta: ["origin": "watch_daily_history"]
                    )
                }
            if !inserts.isEmpty {
                try await auth.client.from("measurements").insert(Array(inserts)).execute()
            }
            uploaded[metric] = inserts.count
            // The account can change while a request is running.
            guard loadedCacheKey == cacheKeyAtStart else { return }
            marks[metric] = max(marks[metric] ?? .distantPast, newest)
            save(marks, as: markKey)
        }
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

    func loadCache() {
        let key = cacheKey() ?? ""
        guard key != loadedCacheKey else { return }
        loadedCacheKey = key
        latest = load("latest") ?? [:]
        activity = load("activity")
        reports = [:]
        collected = []
    }

    private func saveCache() { save(latest, as: "latest") }

    /// Values kept per account and watch, so they survive a restart, a lost connection and no internet.
    func load<Value: Decodable>(_ name: String) -> Value? {
        guard let key = cacheKey(), let data = UserDefaults.standard.data(forKey: "tamyrflow.metric.\(name).\(key)") else { return nil }
        return try? JSONDecoder().decode(Value.self, from: data)
    }

    func save<Value: Encodable>(_ value: Value, as name: String) {
        guard let key = cacheKey(), let data = try? JSONEncoder().encode(value) else { return }
        UserDefaults.standard.set(data, forKey: "tamyrflow.metric.\(name).\(key)")
    }

    // MARK: - Helpers

    private static func key(_ sample: LatestSample) -> String {
        "\(sample.metric)|\(Int(sample.recordedAt.timeIntervalSince1970))"
    }

    private static func clock(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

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
