#if TAMYRFLOW_BETA
import Combine
import Foundation
import VeepooBleSDK

/// Automatic monitoring settings of the watch. The watch measures by itself; the app only reads the history.
///
/// Two SDK mechanisms, never mixed for one metric:
/// - `autoMonitSwitchType != 0`: one record per metric with a switch, an interval and a schedule;
/// - otherwise: on/off bytes in the switch packets. The SDK has no interval or schedule for them.
///
/// Reading the bytes sends nothing: the watch sends the packets on connect and after each change.
/// Settings change only when the user moves a switch.
@MainActor
final class WatchMonitoringService: ObservableObject {
    static let shared = WatchMonitoringService()

    typealias SwitchState = WatchMonitoringLogic.SwitchState

    enum Metric: String, CaseIterable, Identifiable {
        case heartRate = "heart_rate"
        case temperature
        case bloodOxygen = "spo2"
        case bloodPressure = "blood_pressure"

        var id: String { rawValue }

        /// `VPSettingBaseFunctionSwitchType`. SpO2 has none here: its command also rewrites the schedule
        /// to 22:00-08:00, which would cut the all-day readings this watch already makes.
        fileprivate var switchType: Int? {
            switch self {
            case .heartRate: return 5
            case .temperature: return 24
            case .bloodPressure: return 6
            case .bloodOxygen: return nil
            }
        }

        /// `VPAutoMonitTestType`
        fileprivate var monitorType: UInt {
            switch self {
            case .heartRate: return 0
            case .bloodPressure: return 1
            case .bloodOxygen: return 4
            case .temperature: return 5
            }
        }
    }

    struct Setting: Equatable, Identifiable {
        var metric: Metric
        var state: SwitchState
        /// False when the SDK can show the state but cannot change it safely.
        var isEditable: Bool
        var intervalMinutes: Int?
        var intervalOptions: [Int] = []
        var schedule: String?

        var id: String { metric.rawValue }
    }

    enum ConfigRead: String {
        case notRead = "not_read"
        case notConnected = "not_connected"
        case switchPackets = "switch_packets"
        case monitorList = "monitor_list"
        case timeout
        case busy
        case failed
    }

    @Published private(set) var settings: [Setting] = []
    @Published private(set) var wearDetection = SwitchState.unknown
    /// Shown only. Changing the HRV switch has not been verified on the watch.
    @Published private(set) var hrv = SwitchState.unknown
    @Published private(set) var configRead = ConfigRead.notRead
    @Published private(set) var busyMetric: Metric?
    @Published private(set) var isLoading = false
    /// The last change was not confirmed by the watch.
    @Published private(set) var failedMetric: Metric?

    private var models: [VPAutoMonitTestModel] = []
    private var changes: [String] = []
    private weak var ble: BleService?
    private weak var health: VeepooHealthService?
    private static let restoreKey = "tamyrflow.monitoring.restorePulse"

    var visibleSettings: [Setting] { settings.filter { $0.state != .unsupported } }

    private var model: VPPeripheralModel? { ble?.isWatchSessionReady == true ? ble?.connectedDevice : nil }
    private var usesMonitorList: Bool { (model?.autoMonitSwitchType ?? 0) != 0 }

    func attach(ble: BleService, health: VeepooHealthService) {
        self.ble = ble
        self.health = health
    }

    // MARK: - Read

    /// Takes the state the SDK already holds. Safe during any other transfer.
    func refreshKnownState() {
        let known = knownSnapshot()
        if model == nil { models = [] }
        if wearDetection != known.wear { wearDetection = known.wear }
        if settings != known.settings { settings = known.settings }
        if configRead != known.read { configRead = known.read }
        refreshHRV()
    }

    private func refreshHRV() {
        let next = hrvState()
        if hrv != next { hrv = next }
    }

    private func hrvState() -> SwitchState {
        guard let model else { return .unknown }
        let capabilities: Data? = model.deviceFuctionDataTwo
        if capabilities?.count == 20, model.hrvType == 0 { return .unsupported }
        if usesMonitorList {
            guard !models.isEmpty else { return .unknown }
            guard let item = models.first(where: { $0.type.rawValue == 7 }) else { return .unsupported }
            return item.on ? .enabled : .disabled
        }
        return packetState(13, model: model)
    }

    /// Reads the SDK state without changing anything published.
    private func knownSnapshot() -> (wear: SwitchState, settings: [Setting], read: ConfigRead) {
        guard let model else { return (wearDetection, settings, .notConnected) }
        let wear: SwitchState
        switch model.wearMonitoringState {
        case 0: wear = .unsupported
        case 1: wear = .enabled
        case 2: wear = .disabled
        default: wear = .unknown
        }
        if usesMonitorList {
            return (wear, models.isEmpty ? settings : Metric.allCases.map(monitorSetting), configRead)
        }
        let list = Metric.allCases.map { metric in
            Setting(metric: metric, state: knownState(metric, model: model), isEditable: metric.switchType != nil)
        }
        return (wear, list, model.deviceSwitchData == nil ? .notRead : .switchPackets)
    }

    /// Also asks the watch for the monitor list when it has one.
    func load() async {
        refreshKnownState()
        guard model != nil, usesMonitorList, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        guard await WatchBleGate.acquire(.monitoring, waitingUpTo: 15) else {
            configRead = .busy
            return
        }
        defer { WatchBleGate.release(.monitoring) }
        await readMonitorList()
    }

    private func knownState(_ metric: Metric, model: VPPeripheralModel) -> SwitchState {
        guard let type = metric.switchType else {
            guard model.oxygenType != 0 else { return .unsupported }
            switch model.oxygenAutoDetectType {
            case 1: return .enabled
            case 2: return .disabled
            default: return .unknown
            }
        }
        if metric == .temperature, model.temperatureType < 2 { return .unsupported }
        return packetState(type, model: model)
    }

    private func packetState(_ type: Int, model: VPPeripheralModel) -> SwitchState {
        let place = WatchMonitoringLogic.position(ofSwitch: type)
        let packet: Data? = place.secondPacket ? model.deviceSwitchTwoData : model.deviceSwitchData
        return WatchMonitoringLogic.state(packet: packet, index: place.index)
    }

    private func monitorSetting(_ metric: Metric) -> Setting {
        guard let item = models.first(where: { $0.type.rawValue == metric.monitorType }) else {
            return Setting(metric: metric, state: .unsupported, isEditable: false)
        }
        let interval = Int(item.timeInterval)
        return Setting(
            metric: metric,
            state: item.on ? .enabled : .disabled,
            isEditable: true,
            intervalMinutes: interval > 0 ? interval : nil,
            // A pulse interval of 0 is a special sleep mode of the watch and must stay as it is.
            intervalOptions: interval > 0 ? WatchMonitoringLogic.intervals(step: Int(item.minStepValue), current: interval) : [],
            schedule: String(format: "%02d:%02d-%02d:%02d", item.startHour, item.startMinute, item.endHour, item.endMinute)
        )
    }

    private func readMonitorList() async {
        guard let manager = VPPeripheralManage.shareVPPeripheralManager() else {
            configRead = .failed
            return
        }
        let list: [VPAutoMonitTestModel]? = await request(seconds: 6) { finish in
            manager.veepooSDKReadAutoMonitSwitchInfo { list in
                Task { @MainActor in finish(list ?? []) }
            }
        }
        guard let list else {
            configRead = .timeout
            settings = Metric.allCases.map { Setting(metric: $0, state: .timeout, isEditable: false) }
            return
        }
        models = list
        configRead = .monitorList
        settings = Metric.allCases.map(monitorSetting)
        refreshHRV()
    }

    // MARK: - Change

    func setEnabled(_ metric: Metric, _ enabled: Bool) async {
        await change(metric, description: enabled ? "on" : "off") {
            if self.usesMonitorList {
                return await self.writeMonitor(metric) { $0.on = enabled }
            }
            guard let type = metric.switchType else { return false }
            if metric == .heartRate { UserDefaults.standard.removeObject(forKey: Self.restoreKey) }
            return await self.writeSwitch(type, enabled: enabled) == (enabled ? .enabled : .disabled)
        }
    }

    func setInterval(_ metric: Metric, minutes: Int) async {
        guard usesMonitorList, settings.first(where: { $0.metric == metric })?.intervalOptions.contains(minutes) == true else { return }
        await change(metric, description: "interval_\(minutes)") {
            await self.writeMonitor(metric) { $0.timeInterval = UInt16(minutes) }
        }
    }

    private func change(_ metric: Metric, description: String, _ write: () async -> Bool) async {
        guard busyMetric == nil else { return }
        busyMetric = metric
        failedMetric = nil
        defer {
            busyMetric = nil
            refreshKnownState()
        }
        var result = "not_connected"
        if model != nil {
            if health?.isExclusiveMeasuring == true || health?.operation != .idle {
                result = "manual_measure_active"
            } else if await WatchBleGate.acquire(.monitoring, waitingUpTo: 15) {
                result = await write() ? "confirmed" : "not_confirmed"
                WatchBleGate.release(.monitoring)
            } else {
                result = "watch_busy"
            }
        }
        if result != "confirmed" { failedMetric = metric }
        changes.append("\(ISO8601DateFormatter().string(from: Date())) \(metric.rawValue) requested=\(description) result=\(result)")
        changes = Array(changes.suffix(10))
    }

    /// Sends one changed byte inside the last switch packet from the watch, so other settings keep their values.
    /// The result is the byte from the reply of the watch, not the requested value.
    private func writeSwitch(_ type: Int, enabled: Bool) async -> SwitchState {
        guard let model, let manager = VPPeripheralManage.shareVPPeripheralManager(),
              let kind = VPSettingBaseFunctionSwitchType(rawValue: type),
              let target = VPSettingFunctionState(rawValue: enabled ? 1 : 2) else { return .unknown }
        // The SDK does not call back when the packet is absent.
        let before = packetState(type, model: model)
        guard before == .enabled || before == .disabled else { return before }
        let reply: Int? = await request(seconds: 6) { finish in
            manager.veepooSDKSettingBaseFunctionType(kind, settingState: target) { state in
                let raw = state.rawValue
                Task { @MainActor in finish(raw) }
            }
        }
        guard let reply else { return .timeout }
        let confirmed = packetState(type, model: model)
        return reply == target.rawValue ? confirmed : .unknown
    }

    private func writeMonitor(_ metric: Metric, _ edit: (VPAutoMonitTestModel) -> Void) async -> Bool {
        guard let manager = VPPeripheralManage.shareVPPeripheralManager() else { return false }
        // Starts from what the watch has now: it can be changed on the watch itself.
        await readMonitorList()
        guard configRead == .monitorList, let item = models.first(where: { $0.type.rawValue == metric.monitorType }) else { return false }
        edit(item)
        let wanted = (item.on, item.timeInterval)
        let accepted: Bool? = await request(seconds: 6) { finish in
            manager.veepooSDKSetAutoMonitSwitch(with: item) { success, _ in
                Task { @MainActor in finish(success) }
            }
        }
        await readMonitorList()
        guard accepted == true, let saved = models.first(where: { $0.type.rawValue == metric.monitorType }) else { return false }
        return (saved.on, saved.timeInterval) == wanted
    }

    /// Nil when the SDK did not call back in time or raised an exception. Late callbacks are ignored.
    private func request<Value>(seconds: UInt64, _ start: (@escaping (Value) -> Void) -> Void) async -> Value? {
        await withCheckedContinuation { (continuation: CheckedContinuation<Value?, Never>) in
            var isDone = false
            let finish: (Value?) -> Void = { value in
                guard !isDone else { return }
                isDone = true
                continuation.resume(returning: value)
            }
            guard TFTryObjC({ start { finish($0) } }) else {
                finish(nil)
                return
            }
            Task {
                try? await Task.sleep(nanoseconds: seconds * 1_000_000_000)
                finish(nil)
            }
        }
    }

    // MARK: - Live measurement

    /// A live test needs the sensor. Automatic pulse is paused only if it is on, and is turned back on afterwards.
    /// The mark survives a restart, so a lost connection does not leave it off. It names the watch, so another
    /// watch is never changed. Also waits for a running sync, as a live test must not overlap it.
    func pausePulseForMeasurement() async {
        guard await WatchBleGate.acquire(.monitoring, waitingUpTo: 8) else { return }
        defer { WatchBleGate.release(.monitoring) }
        guard let model, !usesMonitorList, knownState(.heartRate, model: model) == .enabled else { return }
        UserDefaults.standard.set(model.deviceAddress, forKey: Self.restoreKey)
        _ = await writeSwitch(5, enabled: false)
    }

    func restorePulseIfNeeded() async {
        guard isRestorePending, await WatchBleGate.acquire(.monitoring, waitingUpTo: 15) else { return }
        await restorePulseHoldingGate()
        WatchBleGate.release(.monitoring)
    }

    private var isRestorePending: Bool {
        guard let address = model?.deviceAddress else { return false }
        return UserDefaults.standard.string(forKey: Self.restoreKey) == address
    }

    /// For the sync, which already holds the gate.
    func restorePulseHoldingGate() async {
        guard isRestorePending, health?.isExclusiveMeasuring != true else { return }
        let state = await writeSwitch(5, enabled: true)
        if state == .enabled { UserDefaults.standard.removeObject(forKey: Self.restoreKey) }
        changes.append("\(ISO8601DateFormatter().string(from: Date())) heart_rate restored_after_measurement result=\(state.rawValue)")
        changes = Array(changes.suffix(10))
        refreshKnownState()
    }

    // MARK: - Other switches of the same packet

    /// One after another: every write copies the packet from the previous reply.
    func applyUnits(metric: Bool, time24h: Bool) async {
        guard model != nil, await WatchBleGate.acquire(.monitoring, waitingUpTo: 15) else { return }
        _ = await writeSwitch(3, enabled: metric)
        _ = await writeSwitch(4, enabled: time24h)
        WatchBleGate.release(.monitoring)
    }

    // MARK: - Report

    func reportLines() -> [String] {
        let known = knownSnapshot()
        var lines = ["autoMonitoring:"]
        lines.append("configRead=\(known.read.rawValue) autoMonitSwitchType=\(model.map { "\($0.autoMonitSwitchType)" } ?? "unknown") wearDetection=\(known.wear.rawValue)")
        if let model {
            lines.append("switchPackets first=\(model.deviceSwitchData == nil ? "missing" : "received") second=\(model.deviceSwitchTwoData == nil ? "missing" : "received") ppgSwitch=\(packetState(17, model: model).rawValue) hrvSwitch=\(packetState(13, model: model).rawValue) oxygenAutoRaw=\(model.oxygenAutoDetectType)")
        }
        for setting in known.settings {
            let interval = setting.intervalMinutes.map { "\($0)" } ?? (usesMonitorList ? "unknown" : "unsupported")
            lines.append("\(setting.metric.rawValue) state=\(setting.state.rawValue) editable=\(setting.isEditable ? "yes" : "no") intervalMin=\(interval) schedule=\(setting.schedule ?? (usesMonitorList ? "unknown" : "unsupported"))")
        }
        lines.append("pulseRestorePending=\(UserDefaults.standard.string(forKey: Self.restoreKey) != nil ? "yes" : "no")")
        lines.append("changes:")
        lines.append(contentsOf: changes.isEmpty ? ["none"] : changes)
        return lines
    }
}
#endif
