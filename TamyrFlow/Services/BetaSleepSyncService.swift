#if DEBUG || TAMYRFLOW_BETA
import Combine
import Foundation
import VeepooBleSDK

/// Manual accurate-sleep sync for DEBUG and the TestFlight Beta configuration.
/// Does not start on connect. Does not write Supabase or HealthKit.
@MainActor
final class BetaSleepSyncService: ObservableObject {
    static let shared = BetaSleepSyncService()

    enum Status: String {
        case idle
        case syncing
        case success
        case noData
        case failed
        case timeout
        case disconnected
        case refused
    }

    struct PhasePoint: Identifiable, Equatable {
        let id: Int
        /// 0 deep, 1 light, 2 REM, 3 insomnia, 4 awake. Nil when the SDK value is outside 0...4.
        let stage: Int?
    }

    struct Segment: Identifiable, Equatable {
        let id: String
        let fallAsleep: String?
        let wake: String?
        let totalMinutes: Int?
        let deepMinutes: Int?
        let lightMinutes: Int?
        let remMinutes: Int?
        let awakeMinutes: Int?
        let awakeCount: Int?
        let phases: [PhasePoint]
        /// Length of one point of the curve, `onePointDuration`.
        var pointSeconds: Int?
    }

    struct DaySnapshot: Equatable {
        var date: String
        var segments: [Segment]
        var loadedFromDatabase: Bool
    }

    struct SyncReport: Equatable {
        var appVersion: String
        var build: String
        var watchModel: String
        var firmware: String
        var connection: String
        var stages: [String]
        var durationSeconds: Double
        var errorCode: String
        var segmentCount: Int
        var syncStatus: String
    }

    @Published private(set) var status: Status = .idle
    @Published private(set) var statusDetail = ""
    @Published private(set) var isSyncing = false
    @Published private(set) var snapshot = DaySnapshot(date: "", segments: [], loadedFromDatabase: false)
    @Published private(set) var lastReport: SyncReport?
    @Published var selectedDate: Date = Calendar.current.startOfDay(for: Date())

    private weak var bleService: BleService?
    private var connectionCancellable: AnyCancellable?
    private var generation = 0
    private var continuation: CheckedContinuation<WaitResult, Never>?
    private var timeoutTask: Task<Void, Never>?
    private var stages: [String] = []
    private let timeoutSeconds: UInt64 = 120

    private init() {}

    func attach(bleService: BleService) {
        self.bleService = bleService
        connectionCancellable = bleService.$connectionStatus
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.isSyncing, status != .verified else { return }
                self.finishWait(.disconnected)
            }
    }

    var availableDates: [Date] {
        let saveDays = Int(bleService?.connectedDevice?.saveDays ?? 3)
        let last = max(saveDays, 0)
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0...last).compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
    }

    func loadSelectedDateFromDatabase() {
        let dateText = Self.dayString(selectedDate)
        guard let model = bleService?.connectedDevice, bleService?.connectionStatus == .verified else {
            snapshot = DaySnapshot(date: dateText, segments: [], loadedFromDatabase: false)
            return
        }
        switch readDatabase(dateText: dateText, tableID: model.deviceAddress) {
        case .records(let segments):
            snapshot = DaySnapshot(date: dateText, segments: segments, loadedFromDatabase: true)
        case .empty, .failed:
            snapshot = DaySnapshot(date: dateText, segments: [], loadedFromDatabase: true)
        }
    }

    struct HomeSleepSummary: Codable, Equatable {
        var date: Date
        var dateText: String
        var minutes: Int
        var fallAsleep: String?
        var wake: String?
    }

    @Published private(set) var homeSleep: HomeSleepSummary?

    /// Reads already stored accurate-sleep rows. Does not start AllData.
    /// Uses one segment, the one with the latest wake time, and does not sum segments.
    func loadLatestStoredSleepForHome() {
        guard let model = bleService?.connectedDevice, bleService?.connectionStatus == .verified else {
            #if TAMYRFLOW_BETA
            homeSleep = MetricHistorySyncService.shared.load("sleep")
            SleepHistoryStore.shared.load(homeSleep?.date ?? selectedDate)
            #else
            homeSleep = nil
            #endif
            return
        }
        let saveDays = max(Int(model.saveDays), 0)
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        var best: HomeSleepSummary?
        var bestWake = Date.distantPast
        for offset in 0...saveDays {
            guard let date = calendar.date(byAdding: .day, value: -offset, to: today) else { continue }
            let dateText = Self.dayString(date)
            guard case .records(let segments) = readDatabase(dateText: dateText, tableID: model.deviceAddress) else { continue }
            guard let chosen = Self.latestSegment(segments), let minutes = chosen.totalMinutes, minutes > 0 else { continue }
            let wakeDate = Self.parseSleepDate(chosen.wake) ?? date
            if best == nil || wakeDate > bestWake {
                bestWake = wakeDate
                best = HomeSleepSummary(
                    date: date,
                    dateText: dateText,
                    minutes: minutes,
                    fallAsleep: chosen.fallAsleep,
                    wake: chosen.wake
                )
            }
        }
        homeSleep = best
        #if TAMYRFLOW_BETA
        if let best { MetricHistorySyncService.shared.save(best, as: "sleep") }
        SleepHistoryStore.shared.load(best?.date ?? selectedDate)
        #endif
    }

    func synchronize() async {
        guard !isSyncing else { return }
        isSyncing = true
        status = .syncing
        statusDetail = ""
        stages = ["start"]
        let startedAt = Date()
        generation += 1
        let current = generation
        defer {
            timeoutTask?.cancel()
            timeoutTask = nil
            TFEndControlledAccurateSleepParse()
            WatchBleGate.release(.sleepSync, cooldown: status == .timeout ? 10 : 0)
            isSyncing = false
        }
        guard await WatchBleGate.acquire(.sleepSync, waitingUpTo: 45) else {
            finish(status: .refused, detail: "busy", error: "watch_busy", startedAt: startedAt, segments: 0)
            return
        }

        let runtime = SDKRuntimeDiagnostics.probe()
        guard runtime.objcFlagCompiled else {
            finish(status: .refused, detail: "config", error: "config", startedAt: startedAt, segments: 0)
            return
        }
        guard runtime.allPresent, TFNSStringTimeCategoryMethodsAvailable() else {
            finish(status: .refused, detail: "methods", error: "nsstring_time_missing", startedAt: startedAt, segments: 0)
            return
        }
        guard let ble = bleService, ble.isSDKConfigured, ble.connectionStatus == .verified,
              let model = ble.connectedDevice else {
            finish(status: .disconnected, detail: "auth", error: "not_verified", startedAt: startedAt, segments: 0)
            return
        }
        guard model.sleepType == 1 else {
            finish(status: .refused, detail: "sleepType", error: "sleep_type", startedAt: startedAt, segments: 0)
            return
        }
        guard let manager = VPPeripheralManage.shareVPPeripheralManager() else {
            finish(status: .failed, detail: "manager", error: "manager_unavailable", startedAt: startedAt, segments: 0)
            return
        }
        guard TFBeginControlledAccurateSleepParse() else {
            finish(status: .refused, detail: "guard", error: "parse_gate", startedAt: startedAt, segments: 0)
            return
        }

        let wait = await waitForAllData(manager: manager, generation: current)
        guard current == generation else { return }

        let dateText = Self.dayString(selectedDate)
        if wait == .disconnected || ble.connectionStatus != .verified {
            finish(status: .disconnected, detail: "disconnect", error: "bluetooth_disconnected", startedAt: startedAt, segments: 0)
            return
        }

        let db = readDatabase(dateText: dateText, tableID: model.deviceAddress)
        switch wait {
        case .disconnected:
            finish(status: .disconnected, detail: "disconnect", error: "bluetooth_disconnected", startedAt: startedAt, segments: 0)
        case .failed(let code):
            finish(status: .failed, detail: code, error: code, startedAt: startedAt, segments: 0)
        case .timeout:
            switch db {
            case .records(let segments):
                snapshot = DaySnapshot(date: dateText, segments: segments, loadedFromDatabase: true)
                finish(status: .timeout, detail: "timeout_with_records", error: "alldata_timeout", startedAt: startedAt, segments: segments.count)
            case .empty:
                snapshot = DaySnapshot(date: dateText, segments: [], loadedFromDatabase: true)
                finish(status: .timeout, detail: "timeout_empty", error: "alldata_timeout", startedAt: startedAt, segments: 0)
            case .failed:
                finish(status: .failed, detail: "db", error: "db_exception", startedAt: startedAt, segments: 0)
            }
        case .complete:
            switch db {
            case .failed:
                finish(status: .failed, detail: "db", error: "db_exception", startedAt: startedAt, segments: 0)
            case .empty:
                snapshot = DaySnapshot(date: dateText, segments: [], loadedFromDatabase: true)
                finish(status: .noData, detail: "empty", error: "none", startedAt: startedAt, segments: 0)
            case .records(let segments):
                snapshot = DaySnapshot(date: dateText, segments: segments, loadedFromDatabase: true)
                finish(status: .success, detail: "ok", error: "none", startedAt: startedAt, segments: segments.count)
            }
        }
    }

    #if TAMYRFLOW_BETA
    /// Reads one stored day without changing the selection. Nil when the watch is not connected or the read failed.
    func storedSegments(on date: Date) -> [Segment]? {
        guard let model = bleService?.connectedDevice, bleService?.connectionStatus == .verified else { return nil }
        switch readDatabase(dateText: Self.dayString(date), tableID: model.deviceAddress) {
        case .records(let segments): return segments
        case .empty: return []
        case .failed: return nil
        }
    }
    #endif

    func shareReportText() -> String {
        let report = lastReport ?? makeReport(startedAt: Date(), error: "none", segments: snapshot.segments.count, status: status.rawValue)
        return [
            "TAMYRFLOW_BETA_SLEEP_REPORT",
            "appVersion=\(report.appVersion)",
            "build=\(report.build)",
            "watchModel=\(report.watchModel)",
            "firmware=\(report.firmware)",
            "connection=\(report.connection)",
            "allDataStages=\(report.stages.joined(separator: ","))",
            "durationSeconds=\(String(format: "%.1f", report.durationSeconds))",
            "errorCode=\(report.errorCode)",
            "segmentCount=\(report.segmentCount)",
            "syncStatus=\(report.syncStatus)"
        ].joined(separator: "\n")
    }

    private enum WaitResult: Equatable {
        case complete
        case timeout
        case disconnected
        case failed(String)
    }

    private enum DBResult {
        case empty
        case records([Segment])
        case failed
    }

    private func waitForAllData(manager: VPPeripheralManage, generation: Int) async -> WaitResult {
        await withCheckedContinuation { continuation in
            self.continuation = continuation
            timeoutTask?.cancel()
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: (self?.timeoutSeconds ?? 120) * 1_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.generation == generation else { return }
                    self.stages.append("timeout")
                    self.finishWait(.timeout)
                }
            }
            let started = TFTryObjC {
                manager.veepooSdkStartReadDeviceAllData { [weak self] (state: VPReadDeviceBaseDataState, totalDay: UInt, currentDay: UInt, progress: UInt) in
                    Task { @MainActor in
                        guard let self, self.generation == generation else { return }
                        self.stages.append("state=\(state.rawValue) day=\(currentDay)/\(totalDay) progress=\(progress)")
                        switch state.rawValue {
                        case 2:
                            self.finishWait(.complete)
                        case 3:
                            self.finishWait(.failed("alldata_invalid"))
                        default:
                            break
                        }
                    }
                }
            }
            if !started {
                finishWait(.failed("alldata_exception"))
            }
        }
    }

    private func finishWait(_ result: WaitResult) {
        guard let continuation else { return }
        self.continuation = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        continuation.resume(returning: result)
    }

    private func readDatabase(dateText: String, tableID: String?) -> DBResult {
        let mac = tableID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !mac.isEmpty else { return .failed }
        var segments: [Segment] = []
        let ok = TFTryObjC {
            let raw = VPDataBaseOperation.veepooSDKGetAccurateSleepData(withDate: dateText, andTableID: mac)
            let models: [VPAccurateSleepModel]
            if let typed = raw as? [VPAccurateSleepModel] {
                models = typed
            } else if let array = raw as? NSArray {
                models = array.compactMap { $0 as? VPAccurateSleepModel }
            } else {
                models = []
            }
            segments = models.enumerated().map { index, model in
                Self.segment(from: model, index: index, dateText: dateText)
            }
        }
        if !ok { return .failed }
        return segments.isEmpty ? .empty : .records(segments)
    }

    private static func segment(from model: VPAccurateSleepModel, index: Int, dateText: String) -> Segment {
        Segment(
            id: "\(dateText)-\(index)",
            fallAsleep: clean(model.sleepTime),
            wake: clean(model.wakeTime),
            totalMinutes: intValue(model.sleepDuration),
            deepMinutes: intValue(model.deepDuration),
            lightMinutes: intValue(model.lightDuration),
            remMinutes: intValue(model.otherDuration),
            awakeMinutes: intValue(model.getUpDuration),
            awakeCount: intValue(model.getUpTimes),
            phases: phases(from: model),
            pointSeconds: intValue(model.onePointDuration)
        )
    }

    private static func phases(from model: VPAccurateSleepModel) -> [PhasePoint] {
        var points: [PhasePoint] = []
        let ok = TFTryObjC {
            let parsed = model.parseSleepLine() as NSArray
            for (offset, element) in parsed.enumerated() {
                let dict = element as? NSDictionary
                let raw = dict?["type"]
                let stage: Int?
                if let number = raw as? NSNumber {
                    let value = number.intValue
                    stage = (0...4).contains(value) ? value : nil
                } else {
                    stage = nil
                }
                points.append(PhasePoint(id: offset, stage: stage))
            }
        }
        return ok ? points : []
    }

    private static func latestSegment(_ segments: [Segment]) -> Segment? {
        segments.max { lhs, rhs in
            let left = parseSleepDate(lhs.wake) ?? .distantPast
            let right = parseSleepDate(rhs.wake) ?? .distantPast
            if left != right { return left < right }
            return (lhs.totalMinutes ?? 0) < (rhs.totalMinutes ?? 0)
        }
    }

    static func parseSleepDate(_ raw: String?) -> Date? {
        guard let text = clean(raw) else { return nil }
        let formats = ["yyyy-MM-dd HH:mm", "yyyy/MM/dd HH:mm", "yyyy-MM-dd HH:mm:ss", "yyyy/MM/dd HH:mm:ss"]
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Calendar.current.timeZone
        for format in formats {
            formatter.dateFormat = format
            if let date = formatter.date(from: text) { return date }
        }
        return nil
    }

    static func clockText(_ raw: String?) -> String? {
        guard let date = parseSleepDate(raw) else {
            guard let text = clean(raw), text.count >= 5 else { return nil }
            let tail = String(text.suffix(5))
            return tail.contains(":") ? tail : nil
        }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    private static func clean(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func intValue(_ value: String?) -> Int? {
        guard let text = clean(value) else { return nil }
        if let int = Int(text) { return int }
        if let double = Double(text) { return Int(double.rounded()) }
        return nil
    }

    private func finish(status: Status, detail: String, error: String, startedAt: Date, segments: Int) {
        self.status = status
        self.statusDetail = detail
        #if TAMYRFLOW_BETA
        if status == .success || status == .noData { SleepHistoryStore.shared.recordSuccessfulSync() }
        #endif
        lastReport = makeReport(
            startedAt: startedAt,
            error: error,
            segments: segments,
            status: status.rawValue
        )
    }

    private func makeReport(startedAt: Date, error: String, segments: Int, status: String) -> SyncReport {
        let info = Bundle.main.infoDictionary
        let model = bleService?.connectedDevice
        return SyncReport(
            appVersion: info?["CFBundleShortVersionString"] as? String ?? "—",
            build: info?["CFBundleVersion"] as? String ?? "—",
            watchModel: Self.safeDeviceField(model?.deviceName),
            firmware: Self.safeDeviceField(model?.deviceVersion),
            connection: bleService?.connectionStatus.rawValue ?? "unknown",
            stages: stages,
            durationSeconds: Date().timeIntervalSince(startedAt),
            errorCode: error,
            segmentCount: segments,
            syncStatus: status
        )
    }

    private static func safeDeviceField(_ value: String?) -> String {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let cleaned = trimmed.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) }
        let text = String(String.UnicodeScalarView(cleaned))
        return text.isEmpty ? "—" : text
    }

    private static func dayString(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = Calendar.current.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
#endif
