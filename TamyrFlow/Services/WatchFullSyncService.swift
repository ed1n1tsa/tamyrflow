#if TAMYRFLOW_BETA
import Auth
import Combine
import Foundation
import VeepooBleSDK

/// Reads the watch history with AllData and refreshes everything that depends on it.
///
/// With `temperatureType == 5` the SDK reads temperature and per-minute pulse only inside the daily
/// blocks of AllData: `handleOneDayDailyData:` -> `VPHandleDeviceDailyData`. The first run of a day reads
/// all saved days, the next ones only the packets added since.
///
/// Starts no sensor. One run at a time: a request made during a run waits for that run.
@MainActor
final class WatchFullSyncService: ObservableObject {
    static let shared = WatchFullSyncService()

    enum StageStatus: String {
        case running = "Running"
        case complete = "Complete"
        case timeout = "Timeout"
        case failed = "Failed"
    }

    struct Stage: Equatable {
        var name: String
        var status: StageStatus
        var startedAt: Date
        var durationMs = 0
        var progress: UInt = 0
    }

    private enum WaitResult: Equatable {
        case complete
        case timeout(String)
        case failed(String)
    }

    private struct Run {
        var trigger: WatchSyncTrigger
        var startedAt: Date
        var allData: WatchHistoryLogic.Outcome?
        var outcome: WatchHistoryLogic.Outcome?
        var error = "none"
        var parts: [(name: String, status: String)] = []
        var durations: [(name: String, ms: Int)] = []
        var totalMs = 0
    }

    @Published private(set) var isRunning = false
    /// Result of the last finished run. Restored after a restart.
    @Published private(set) var outcome: WatchHistoryLogic.Outcome?
    /// When the watch was last read completely.
    @Published private(set) var lastCompleteAt: Date?
    /// Changes after every run, so screens know when to reload.
    @Published private(set) var finishedAt: Date?
    @Published private(set) var stages: [Stage] = []
    @Published private(set) var autoSyncEnabled = true
    /// The app closed during AllData several times in a row, so the automatic sync was turned off.
    @Published private(set) var isPausedForSafety = false

    private var current: Task<Void, Never>?
    private var periodicTask: Task<Void, Never>?
    private var isAppActive = false
    private var lastStart: Date?
    private var lastAllDataFinish: Date?
    private var failures = 0
    private var lastRun: Run?
    private var history: [String] = []
    private var skipped: [String: Int] = [:]
    private var runCount = 0
    private var allDataMs = 0
    private var handlerReport = "none"
    private var lateCallbacks = 0

    private weak var ble: BleService?
    private weak var health: VeepooHealthService?
    private weak var auth: AuthService?
    private var generation = 0
    private var continuation: CheckedContinuation<WaitResult, Never>?
    private var watchdog: Task<Void, Never>?
    private var connectionObserver: AnyCancellable?
    private var lastActivityAt = Date()

    private static let enabledKey = "tamyrflow.alldata.autoEnabled"
    private static let pausedKey = "tamyrflow.alldata.pausedForSafety"
    private static let inFlightKey = "tamyrflow.alldata.inFlight"
    private static let interruptionsKey = "tamyrflow.alldata.interruptions"
    private let totalLimit: TimeInterval = 300

    private init() {
        let defaults = UserDefaults.standard
        autoSyncEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        isPausedForSafety = defaults.bool(forKey: Self.pausedKey)
        if defaults.bool(forKey: Self.inFlightKey) {
            defaults.set(false, forKey: Self.inFlightKey)
            let interruptions = defaults.integer(forKey: Self.interruptionsKey) + 1
            defaults.set(interruptions, forKey: Self.interruptionsKey)
            if interruptions >= WatchSyncPolicy.interruptionLimit {
                autoSyncEnabled = false
                isPausedForSafety = true
                defaults.set(false, forKey: Self.enabledKey)
                defaults.set(true, forKey: Self.pausedKey)
            }
        }
    }

    func attach(ble: BleService, health: VeepooHealthService, auth: AuthService) {
        self.ble = ble
        self.health = health
        self.auth = auth
        MetricHistorySyncService.shared.attach(ble: ble, auth: auth)
        HRVHistoryStore.shared.attach(ble: ble, auth: auth)
        ManualStoreCheckService.shared.attach(ble: ble, health: health)
        WatchMonitoringService.shared.attach(ble: ble, health: health)
        lastCompleteAt = MetricHistorySyncService.shared.load("lastCompleteAt")
        outcome = (MetricHistorySyncService.shared.load("lastOutcome") as String?).flatMap { WatchHistoryLogic.Outcome(rawValue: $0) }
        connectionObserver = ble.$connectionStatus
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard status != .verified else { return }
                self?.finishWait(.failed("disconnected"))
            }
    }

    func setAutoSyncEnabled(_ enabled: Bool) {
        autoSyncEnabled = enabled
        isPausedForSafety = false
        failures = 0
        UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
        UserDefaults.standard.set(false, forKey: Self.pausedKey)
        UserDefaults.standard.set(0, forKey: Self.interruptionsKey)
    }

    /// The periodic sync lives only while the app is on screen.
    func setAppActive(_ active: Bool) {
        guard active != isAppActive else { return }
        isAppActive = active
        periodicTask?.cancel()
        periodicTask = nil
        guard active else {
            // The system may close a suspended app. That is not a crash of AllData.
            UserDefaults.standard.set(false, forKey: Self.inFlightKey)
            return
        }
        periodicTask = Task { [weak self] in
            HRVHistoryStore.shared.requestSync()
            await self?.sync(.foreground)
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                guard !Task.isCancelled else { return }
                await self?.sync(.periodic)
            }
        }
    }

    func sync(_ trigger: WatchSyncTrigger) async {
        if let current {
            skipped["joined", default: 0] += 1
            await current.value
            return
        }
        guard WatchSyncPolicy.shouldStart(trigger, now: Date(), lastStart: lastStart, lastFinish: lastAllDataFinish, failures: failures) else {
            skipped["fresh_or_backoff", default: 0] += 1
            return
        }
        // Not cancelled with the caller: a closed screen must not leave AllData half read.
        let task = Task { await self.perform(trigger) }
        current = task
        await task.value
    }

    // MARK: - Run

    private func perform(_ trigger: WatchSyncTrigger) async {
        defer { current = nil }
        // The watch needs a moment after the password check before a long transfer.
        if trigger == .connected { try? await Task.sleep(nanoseconds: 1_500_000_000) }

        if let refusal = refusalReason(trigger) {
            skipped[refusal, default: 0] += 1
            guard trigger == .manualCheck else { return }
            var run = Run(trigger: trigger, startedAt: Date())
            run.error = refusal
            run.outcome = .failed
            lastRun = run
            outcome = .failed
            finishedAt = Date()
            return
        }
        guard let ble, let health, let auth, WatchBleGate.acquire(.fullSync) else {
            skipped["watch_busy", default: 0] += 1
            return
        }

        var run = Run(trigger: trigger, startedAt: Date())
        isRunning = true
        lastStart = run.startedAt
        stages = []
        runCount += 1

        func timed<T>(_ name: String, _ work: () async -> T) async -> T {
            let start = Date()
            let value = await work()
            run.durations.append((name, Int(Date().timeIntervalSince(start) * 1000)))
            return value
        }

        let metrics = MetricHistorySyncService.shared
        let hrvAccount = auth.session?.user.id.uuidString
        let hrvDevice = hrvAccount.flatMap { ble.pairedDeviceAddress(of: $0) }
        let known = metrics.databaseKeys()

        await WatchMonitoringService.shared.restorePulseHoldingGate()
        // The connect handler has just read the battery.
        if trigger != .connected { await timed("battery") { await ble.readBatteryAsync() } }
        run.parts.append(("battery", ble.batteryInfo == nil ? "missing" : "ok"))
        let totals = await timed("steps") { await health.fetchRealtimeStepTotals() }
        metrics.noteActivity(totals)
        run.parts.append(("steps", totals.steps == nil ? "missing" : "ok"))
        run.parts.append(("calories", totals.caloriesKcal == nil ? "missing" : "ok"))
        run.parts.append(("distance", totals.distanceKm == nil ? "missing" : "ok"))

        if autoSyncEnabled || trigger == .manualCheck {
            let result = await timed("allData") { await readAllData(isManual: trigger == .manualCheck) }
            allDataMs += run.durations.last?.ms ?? 0
            switch result {
            case .complete:
                WatchBleGate.release(.fullSync)
                run.allData = TFDayHandlerExceptionCount() == 0 ? .complete : .partial
                if run.allData != .complete { run.error = "parser_exception" }
            case .timeout(let code):
                WatchBleGate.release(.fullSync, cooldown: 10)
                run.allData = .timeout
                run.error = code
            case .failed(let code):
                WatchBleGate.release(.fullSync, cooldown: 10)
                run.allData = .failed
                run.error = code
            }
            // A lost connection is not a failure of AllData: the next connect may read at once.
            if run.error != "disconnected" {
                failures = run.allData == .complete ? 0 : failures + 1
                lastAllDataFinish = Date()
            }
        } else {
            WatchBleGate.release(.fullSync)
            run.error = isPausedForSafety ? "auto_paused_for_safety" : "auto_disabled"
            lastAllDataFinish = Date()
        }

        await timed("database") { metrics.readDatabase(known: known) }
        WatchMonitoringService.shared.refreshKnownState()
        let sleep = BetaSleepSyncService.shared
        sleep.loadLatestStoredSleepForHome()
        sleep.loadSelectedDateFromDatabase()
        if run.allData == .complete { SleepHistoryStore.shared.recordSuccessfulSync() }
        run.parts.append(("sleep", sleep.homeSleep == nil ? "missing" : "ok"))
        // HRV is read after the other metrics and does not take part in the sync status.
        if run.allData == .complete || run.allData == .partial,
           let hrvAccount, auth.session?.user.id.uuidString == hrvAccount,
           let hrvDevice, ble.pairedDeviceAddress(of: hrvAccount) == hrvDevice {
            run.parts.append(("hrv", HRVHistoryStore.shared.importStoredRecords().rawValue))
        }

        // The watch part is over. The screen shows the new values before the upload.
        run.outcome = WatchHistoryLogic.overall(
            allData: run.allData,
            metricsWithRecords: metrics.metricsWithRecords,
            metricCount: MetricHistorySyncService.metricCount
        )
        outcome = run.outcome
        metrics.save(run.outcome?.rawValue ?? "", as: "lastOutcome")
        if run.outcome == .complete {
            lastCompleteAt = Date()
            metrics.save(Date(), as: "lastCompleteAt")
        }
        isRunning = false

        await timed("cloud") {
            await metrics.upload()
            await WatchMetricsBridge.persistBandDayTotals(
                auth: auth,
                steps: totals.steps,
                caloriesKcal: totals.caloriesKcal,
                sleepMinutes: nil
            )
        }
        run.totalMs = Int(Date().timeIntervalSince(run.startedAt) * 1000)
        lastRun = run
        history.append("\(ISO8601DateFormatter().string(from: run.startedAt)) \(trigger.rawValue) allData=\(run.allData?.rawValue ?? "off") status=\(run.outcome?.rawValue ?? "none") ms=\(run.totalMs) error=\(run.error)")
        history = Array(history.suffix(10))
        finishedAt = Date()
    }

    private func refusalReason(_ trigger: WatchSyncTrigger) -> String? {
        guard isAppActive || trigger == .manualCheck else { return "app_in_background" }
        guard auth?.session != nil else { return "signed_out" }
        guard let ble, ble.isSDKConfigured, ble.isWatchSessionReady, let model = ble.connectedDevice else {
            return "not_verified"
        }
        guard TFNSStringTimeCategoryMethodsAvailable() else { return "nsstring_time_missing" }
        guard TFAllDataHandlerSignaturesMatch() else { return "handler_signature_mismatch" }
        guard model.sleepType == 1 else { return "unsupported_sleep_type" }
        guard let health, !health.isExclusiveMeasuring, health.operation == .idle else { return "manual_measure_active" }
        return nil
    }

    // MARK: - AllData

    private func readAllData(isManual: Bool) async -> WaitResult {
        guard let manager = VPPeripheralManage.shareVPPeripheralManager() else { return .failed("manager_missing") }
        TFResetDayHandlerCounters()
        guard TFBeginControlledAccurateSleepParse() else { return .failed("guard_refused") }
        let defaults = UserDefaults.standard
        defaults.set(true, forKey: Self.inFlightKey)
        // The SDK reports nothing while it reads sleep. An automatic run gives up sooner to free the watch.
        let result = await waitForAllData(manager: manager, silenceLimit: isManual ? 60 : 20)
        TFEndControlledAccurateSleepParse()
        defaults.set(false, forKey: Self.inFlightKey)
        if result == .complete { defaults.set(0, forKey: Self.interruptionsKey) }
        handlerReport = TFDayHandlerReport()
        return result
    }

    private func waitForAllData(manager: VPPeripheralManage, silenceLimit: TimeInterval) async -> WaitResult {
        generation += 1
        let current = generation
        let startedAt = Date()
        lastActivityAt = startedAt
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            beginStage("sleep")
            watchdog = Task { [weak self] in
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    guard let self, !Task.isCancelled, self.generation == current else { return }
                    if Date().timeIntervalSince(self.lastActivityAt) > silenceLimit {
                        self.finishWait(.timeout("timeout_no_progress"))
                    } else if Date().timeIntervalSince(startedAt) > self.totalLimit {
                        self.finishWait(.timeout("timeout_total"))
                    }
                }
            }
            let started = TFTryObjC {
                manager.veepooSdkStartReadDeviceAllData { [weak self] (state: VPReadDeviceBaseDataState, _: UInt, day: UInt, progress: UInt) in
                    let raw = state.rawValue
                    Task { @MainActor in
                        self?.handle(state: raw, day: day, progress: progress, generation: current)
                    }
                }
            }
            if !started { finishWait(.failed("start_exception")) }
        }
    }

    /// `day` is 1 for today. The first progress report means that the sleep stage has ended.
    private func handle(state: Int, day: UInt, progress: UInt, generation: Int) {
        guard generation == self.generation, continuation != nil else {
            lateCallbacks += 1
            return
        }
        lastActivityAt = Date()
        switch state {
        case 1:
            let name = "daily_day_\(max(Int(day) - 1, 0))"
            if stages.last?.name != name {
                closeStage(.complete)
                beginStage(name)
            }
            stages[stages.count - 1].progress = min(progress, 100)
        case 2:
            finishWait(.complete)
        case 3:
            finishWait(.failed("sdk_invalid_state"))
        default:
            break
        }
    }

    private func beginStage(_ name: String) {
        stages.append(Stage(name: name, status: .running, startedAt: Date()))
    }

    private func closeStage(_ status: StageStatus) {
        guard let last = stages.indices.last, stages[last].status == .running else { return }
        stages[last].status = status
        stages[last].durationMs = Int(Date().timeIntervalSince(stages[last].startedAt) * 1000)
    }

    private func finishWait(_ result: WaitResult) {
        guard let continuation else { return }
        self.continuation = nil
        watchdog?.cancel()
        watchdog = nil
        switch result {
        case .complete: closeStage(.complete)
        case .timeout: closeStage(.timeout)
        case .failed: closeStage(.failed)
        }
        continuation.resume(returning: result)
    }

    // MARK: - Report

    func reportLines() -> [String] {
        let iso = ISO8601DateFormatter()
        var lines = ["watchSync:"]
        lines.append("status=\(isRunning ? "Running" : (outcome?.rawValue ?? "not_run")) lastComplete=\(lastCompleteAt.map { iso.string(from: $0) } ?? "none")")
        lines.append("autoSync=\(autoSyncEnabled ? "on" : (isPausedForSafety ? "paused_for_safety" : "off")) failuresInRow=\(failures) interruptedRuns=\(UserDefaults.standard.integer(forKey: Self.interruptionsKey))")
        lines.append("sinceLaunch runs=\(runCount) allDataMs=\(allDataMs) skipped=\(WatchHistoryLogic.summary(skipped))")
        if let run = lastRun {
            lines.append("trigger=\(run.trigger.rawValue) startedAt=\(iso.string(from: run.startedAt)) durationMs=\(run.totalMs) error=\(run.error)")
            lines.append("allData=\(run.allData?.rawValue ?? "off") metricsWithRecords=\(MetricHistorySyncService.shared.metricsWithRecords)/\(MetricHistorySyncService.metricCount) cloud=\(MetricHistorySyncService.shared.cloudStatus.rawValue)")
            lines.append(run.parts.map { "\($0.name)=\($0.status)" }.joined(separator: " "))
            lines.append("steps=\(run.durations.map { "\($0.name):\($0.ms)" }.joined(separator: ","))")
        }
        lines.append("allDataStages=\(stages.isEmpty ? "none" : stages.map(\.name).joined(separator: ","))")
        for stage in stages {
            lines.append("stage \(stage.name) status=\(stage.status.rawValue) durationMs=\(stage.durationMs) progress=\(stage.progress)")
        }
        lines.append("handlers(forwarded/dropped/exceptions) \(handlerReport)")
        lines.append("lateCallbacks=\(lateCallbacks)")
        lines.append("history:")
        lines.append(contentsOf: history.isEmpty ? ["none"] : history)
        return lines
    }
}
#endif
