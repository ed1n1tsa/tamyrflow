#if TAMYRFLOW_BETA
import Combine
import Foundation
import VeepooBleSDK

/// Manual AllData check for Beta. Never starts on its own.
///
/// With `temperatureType == 5` the SDK reads temperature and per-minute pulse only inside the daily
/// blocks of AllData: `handleOneDayDailyData:` -> `VPHandleDeviceDailyData`. The separate temperature
/// command returns without sending anything.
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

    @Published private(set) var isRunning = false
    @Published private(set) var outcome: WatchHistoryLogic.Outcome?
    @Published private(set) var stages: [Stage] = []
    private(set) var errorCode = "none"
    private(set) var durationMs = 0
    private(set) var finishedAt: Date?
    private var handlerReport = "none"
    private var lateCallbacks = 0

    private weak var ble: BleService?
    private weak var health: VeepooHealthService?
    private var generation = 0
    private var continuation: CheckedContinuation<WaitResult, Never>?
    private var watchdog: Task<Void, Never>?
    private var connectionObserver: AnyCancellable?
    private var lastActivityAt = Date()

    /// The SDK reports nothing while it reads sleep, so silence is allowed for a while.
    private let silenceLimit: TimeInterval = 60
    private let totalLimit: TimeInterval = 300

    func attach(ble: BleService, health: VeepooHealthService) {
        self.ble = ble
        self.health = health
        connectionObserver = ble.$connectionStatus
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard status != .verified else { return }
                self?.finishWait(.failed("disconnected"))
            }
    }

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        outcome = nil
        stages = []
        errorCode = "none"
        handlerReport = "none"
        lateCallbacks = 0
        let startedAt = Date()
        defer {
            isRunning = false
            durationMs = Int(Date().timeIntervalSince(startedAt) * 1000)
            finishedAt = Date()
        }

        if let refusal = refusalReason() {
            errorCode = refusal
            outcome = .failed
            return
        }
        guard let manager = VPPeripheralManage.shareVPPeripheralManager() else {
            errorCode = "manager_missing"
            outcome = .failed
            return
        }
        guard WatchBleGate.acquire(.fullSync) else {
            errorCode = "watch_busy:\(WatchBleGate.owner?.rawValue ?? "cooldown")"
            outcome = .failed
            return
        }

        let metrics = MetricHistorySyncService.shared
        let baseline = metrics.databaseKeys()
        TFResetDayHandlerCounters()
        guard TFBeginControlledAccurateSleepParse() else {
            WatchBleGate.release(.fullSync)
            errorCode = "guard_refused"
            outcome = .failed
            return
        }
        let result = await waitForAllData(manager: manager)
        TFEndControlledAccurateSleepParse()
        handlerReport = TFDayHandlerReport()

        switch result {
        case .complete:
            WatchBleGate.release(.fullSync)
        case .timeout(let code), .failed(let code):
            errorCode = code
            WatchBleGate.release(.fullSync, cooldown: 10)
            if ble?.isWatchSessionReady == true {
                try? await Task.sleep(nanoseconds: 10_500_000_000)
            }
        }
        if errorCode == "none", TFDayHandlerExceptionCount() > 0 { errorCode = "parser_exception" }

        await metrics.sync(reason: "full_check", force: true, baseline: baseline)
        BetaSleepSyncService.shared.loadLatestStoredSleepForHome()

        switch result {
        case .complete where errorCode == "none":
            outcome = metrics.outcome ?? .partial
        case .failed where metrics.recordCount == 0:
            outcome = .failed
        case .timeout where metrics.recordCount == 0:
            outcome = .timeout
        default:
            outcome = .partial
        }
    }

    func reportLines() -> [String] {
        var lines = ["allDataCheck:"]
        lines.append("status=\(isRunning ? "Running" : (outcome?.rawValue ?? "not_run"))")
        lines.append("finishedAt=\(finishedAt.map { ISO8601DateFormatter().string(from: $0) } ?? "none")")
        lines.append("durationMs=\(durationMs)")
        lines.append("error=\(errorCode)")
        lines.append("allDataStages=\(stages.isEmpty ? "none" : stages.map(\.name).joined(separator: ","))")
        for stage in stages {
            lines.append("stage \(stage.name) status=\(stage.status.rawValue) durationMs=\(stage.durationMs) progress=\(stage.progress)")
        }
        lines.append("lastCompletedStage=\(stages.last { $0.status == .complete }?.name ?? "none")")
        lines.append("handlers(forwarded/dropped/exceptions) \(handlerReport)")
        lines.append("lateCallbacks=\(lateCallbacks)")
        return lines
    }

    private func refusalReason() -> String? {
        guard let ble, ble.isSDKConfigured, ble.isWatchSessionReady, let model = ble.connectedDevice else {
            return "not_verified"
        }
        guard TFNSStringTimeCategoryMethodsAvailable() else { return "nsstring_time_missing" }
        guard TFAllDataHandlerSignaturesMatch() else { return "handler_signature_mismatch" }
        guard model.sleepType == 1 else { return "unsupported_sleep_type" }
        guard let health, !health.isExclusiveMeasuring, health.operation == .idle else { return "manual_measure_active" }
        return nil
    }

    private func waitForAllData(manager: VPPeripheralManage) async -> WaitResult {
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
                    if Date().timeIntervalSince(self.lastActivityAt) > self.silenceLimit {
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
}
#endif
