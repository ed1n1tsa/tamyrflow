#if DEBUG
import Combine
import Foundation
import UIKit
import VeepooBleSDK

/// DEBUG-only watch capability probe. Reads SDK flags after verify; does not change watch settings,
/// does not request AllData / sleep / HRV dumps.
@MainActor
final class WatchCapabilityDiagnostics: ObservableObject {
    static let shared = WatchCapabilityDiagnostics()

    enum SupportStatus: String {
        case supported = "Поддерживается"
        case unsupported = "Не поддерживается"
        case unknown = "Не удалось определить"
    }

    struct AutoMonitRow: Equatable, Identifiable {
        var id: String { "\(typeRaw)-\(typeName)" }
        let typeRaw: Int
        let typeName: String
        let isOn: Bool
        let intervalMinutes: Int
        let startTime: String
        let endTime: String
        let supportsRangeTime: Bool
    }

    struct Snapshot: Equatable {
        var capturedAt: Date
        var connectionReady: Bool
        var modelName: String
        var deviceVersion: String
        var cpuTypeRaw: String
        var cpuTypeLabel: String
        var sleepTypeRaw: String
        var stressTypeRaw: String
        var hrvTypeRaw: String
        var hrvSupportAllDayRaw: String
        var healthGlanceTypeRaw: String
        var healthGlanceTypeLabel: String
        var saveDaysRaw: String
        var ordinarySleep: SupportStatus
        var preciseSleep: SupportStatus
        var stress: SupportStatus
        var hrv: SupportStatus
        var autoMonitoring: SupportStatus
        var autoMonitRows: [AutoMonitRow]
        var autoMonitNote: String
    }

    @Published private(set) var snapshot: Snapshot?
    @Published private(set) var isRefreshing = false
    @Published private(set) var lastCopyMessage: String?

    private weak var bleService: BleService?
    private var cancellables = Set<AnyCancellable>()
    private var refreshTask: Task<Void, Never>?
    private var refreshGeneration = 0
    private let logPrefix = "[TAMYRFLOW_DIAGNOSTICS]"

    private init() {}

    func attach(bleService: BleService) {
        self.bleService = bleService
        cancellables.removeAll()
        bleService.$connectionStatus
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self else { return }
                switch status {
                case .verified:
                    self.refreshTask?.cancel()
                    self.refreshGeneration += 1
                    let generation = self.refreshGeneration
                    self.refreshTask = Task { await self.refresh(generation: generation) }
                case .connecting, .connected, .disconnected, .failed, .timeout:
                    self.refreshTask?.cancel()
                    self.refreshGeneration += 1
                    self.isRefreshing = false
                    self.publishDisconnected()
                }
            }
            .store(in: &cancellables)
    }

    func refresh() async {
        refreshGeneration += 1
        await refresh(generation: refreshGeneration)
    }

    private func refresh(generation: Int) async {
        guard generation == refreshGeneration else { return }
        isRefreshing = true
        defer {
            if generation == refreshGeneration {
                isRefreshing = false
            }
        }

        guard let ble = bleService, ble.isSDKConfigured else {
            publishUnavailable(reason: "sdk_not_configured")
            return
        }
        guard ble.connectionStatus == .verified, let model = ble.connectedDevice ?? VPBleCentralManage.sharedBleManager()?.peripheralModel else {
            publishDisconnected()
            return
        }

        // Let verify settle; do not issue AllData / sleep / HRV reads.
        try? await Task.sleep(nanoseconds: 1_200_000_000)
        guard generation == refreshGeneration, !Task.isCancelled else { return }
        guard ble.connectionStatus == .verified else {
            publishDisconnected()
            return
        }

        let liveModel = ble.connectedDevice ?? model
        let auto = await readAutoMonitSwitchInfo()
        guard generation == refreshGeneration, !Task.isCancelled else { return }
        guard ble.connectionStatus == .verified else {
            publishDisconnected()
            return
        }
        let snap = buildSnapshot(model: liveModel, auto: auto)
        snapshot = snap
        log(snap)
    }

    func copyReportToPasteboard() {
        var lines: [String] = []
        if let snapshot {
            lines.append(reportText(snapshot))
        } else {
            lines.append("TAMYRFLOW_DIAGNOSTICS")
            lines.append(contentsOf: SDKRuntimeDiagnostics.reportLines())
        }
        UIPasteboard.general.string = lines.joined(separator: "\n")
        lastCopyMessage = "Отчёт скопирован"
        logLine("report_copied")
    }

    // MARK: - SDK reads

    private struct AutoMonitRead {
        var status: SupportStatus
        var rows: [AutoMonitRow]
        var note: String
    }

    @MainActor
    private final class AutoMonitResumeBox {
        var finish: ((AutoMonitRead) -> Void)?
        private var resumed = false

        func resume(_ value: AutoMonitRead) {
            guard !resumed else { return }
            resumed = true
            finish?(value)
            finish = nil
        }
    }

    private func readAutoMonitSwitchInfo() async -> AutoMonitRead {
        guard let manager = VPPeripheralManage.shareVPPeripheralManager() else {
            return AutoMonitRead(status: .unknown, rows: [], note: "VPPeripheralManage недоступен")
        }

        let box = AutoMonitResumeBox()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                box.finish = { value in
                    continuation.resume(returning: value)
                }

                let started = TFTryObjC {
                    manager.veepooSDKReadAutoMonitSwitchInfo { list in
                        Task { @MainActor in
                            let models = Self.autoMonitModels(from: list)
                            if models.isEmpty {
                                // Empty callback is ambiguous: SDK does not document empty == unsupported.
                                box.resume(AutoMonitRead(
                                    status: .unknown,
                                    rows: [],
                                    note: "Ответ пустой — статус автомониторинга не определён"
                                ))
                            } else {
                                let rows = models.map { Self.mapAutoMonit($0) }
                                box.resume(AutoMonitRead(
                                    status: .supported,
                                    rows: rows,
                                    note: "Получен список veepooSDKReadAutoMonitSwitchInfo"
                                ))
                            }
                        }
                    }
                }

                if !started {
                    box.resume(AutoMonitRead(status: .unknown, rows: [], note: "Исключение при чтении автомониторинга"))
                    return
                }

                Task { @MainActor in
                    try? await Task.sleep(nanoseconds: 8_000_000_000)
                    box.resume(AutoMonitRead(status: .unknown, rows: [], note: "Таймаут чтения автомониторинга"))
                }
            }
        } onCancel: {
            Task { @MainActor in
                box.resume(AutoMonitRead(status: .unknown, rows: [], note: "Чтение автомониторинга отменено"))
            }
        }
    }

    private static func autoMonitModels(from list: Any?) -> [VPAutoMonitTestModel] {
        if let typed = list as? [VPAutoMonitTestModel] { return typed }
        if let arr = list as? NSArray {
            return arr.compactMap { $0 as? VPAutoMonitTestModel }
        }
        return []
    }

    private static func mapAutoMonit(_ model: VPAutoMonitTestModel) -> AutoMonitRow {
        AutoMonitRow(
            typeRaw: Int(model.type.rawValue),
            typeName: autoMonitTypeName(model.type),
            isOn: model.on,
            intervalMinutes: Int(model.timeInterval),
            startTime: String(format: "%02d:%02d", model.startHour, model.startMinute),
            endTime: String(format: "%02d:%02d", model.endHour, model.endMinute),
            supportsRangeTime: model.supportRangeTime
        )
    }

    /// Names only for raw values listed in `VPAutoMonitTestType`. Unknown raw values stay numeric.
    private static func autoMonitTypeName(_ type: VPAutoMonitTestType) -> String {
        switch type.rawValue {
        case 0: return "HeartRate"
        case 1: return "BloodPressure"
        case 2: return "BloodGlucose"
        case 3: return "Stress"
        case 4: return "BloodOxygen"
        case 5: return "BodyTemperature"
        case 6: return "Lorentz"
        case 7: return "HRV"
        case 8: return "BloodComponents"
        default: return "Unknown(\(type.rawValue))"
        }
    }

    // MARK: - Snapshot / SDK interpretation

    private func buildSnapshot(model: VPPeripheralModel, auto: AutoMonitRead) -> Snapshot {
        let sleepType = model.sleepType
        let stressType = model.stressType
        let hrvType = model.hrvType
        let glance = model.healthGlanceType
        let cpu = model.cpuType

        return Snapshot(
            capturedAt: Date(),
            connectionReady: true,
            modelName: sanitized(model.deviceName) ?? "—",
            deviceVersion: sanitized(model.deviceVersion) ?? "—",
            cpuTypeRaw: "\(cpu)",
            cpuTypeLabel: cpuTypeLabel(cpu),
            sleepTypeRaw: "\(sleepType)",
            stressTypeRaw: "\(stressType)",
            hrvTypeRaw: "\(hrvType)",
            hrvSupportAllDayRaw: model.hrvSupportAllDay ? "YES" : "NO",
            healthGlanceTypeRaw: "\(glance)",
            healthGlanceTypeLabel: healthGlanceLabel(glance),
            saveDaysRaw: "\(model.saveDays)",
            ordinarySleep: ordinarySleepStatus(sleepType),
            preciseSleep: preciseSleepStatus(sleepType),
            stress: stressStatus(stressType),
            hrv: hrvStatus(hrvType),
            autoMonitoring: auto.status,
            autoMonitRows: auto.rows,
            autoMonitNote: auto.note
        )
    }

    /// VPPeripheralModel: 0 = ordinary sleep; 1/3 = precise sleep.
    /// VPDataBaseOperation: sleepType 0 → ordinary API; 1 → precise API.
    private func ordinarySleepStatus(_ sleepType: Int) -> SupportStatus {
        switch sleepType {
        case 0: return .supported
        case 1, 3: return .unsupported
        default: return .unknown
        }
    }

    private func preciseSleepStatus(_ sleepType: Int) -> SupportStatus {
        switch sleepType {
        case 1, 3: return .supported
        case 0: return .unsupported
        default: return .unknown
        }
    }

    /// VPPeripheralModel: 「压力，0/1为不支持」. Other values are not listed as supported codes.
    private func stressStatus(_ stressType: UInt) -> SupportStatus {
        switch stressType {
        case 0, 1: return .unsupported
        default: return .unknown
        }
    }

    /// VPPeripheralModel: non-zero hrvType means HRV function is present.
    private func hrvStatus(_ hrvType: Int) -> SupportStatus {
        hrvType == 0 ? .unsupported : .supported
    }

    /// VPPeripheralModel cpuType (ObjC `CPUType`): 1 = JieLi; 3/4 = Zhongke. Other values undocumented here.
    private func cpuTypeLabel(_ cpu: UInt) -> String {
        switch cpu {
        case 1: return "JieLi / 杰理 (документировано)"
        case 3, 4: return "Zhongke / 中科 (документировано)"
        default: return "Не удалось определить"
        }
    }

    /// VPPeripheralModel: 0 unsupported; 1 custom; 2 public.
    private func healthGlanceLabel(_ value: UInt) -> String {
        switch value {
        case 0: return "Не поддерживается"
        case 1: return "定制功能"
        case 2: return "公版功能"
        default: return "Не удалось определить"
        }
    }

    private func nonEmpty(_ value: String?) -> String? {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : trimmed
    }

    /// SDK strings can contain line breaks; strip control characters before log/report output.
    private func sanitized(_ value: String?) -> String? {
        guard let raw = nonEmpty(value) else { return nil }
        let cleaned = String(raw.unicodeScalars.filter { !CharacterSet.controlCharacters.contains($0) })
        return nonEmpty(cleaned)
    }

    private func publishDisconnected() {
        let snap = Snapshot(
            capturedAt: Date(),
            connectionReady: false,
            modelName: "—",
            deviceVersion: "—",
            cpuTypeRaw: "—",
            cpuTypeLabel: "Не удалось определить",
            sleepTypeRaw: "—",
            stressTypeRaw: "—",
            hrvTypeRaw: "—",
            hrvSupportAllDayRaw: "—",
            healthGlanceTypeRaw: "—",
            healthGlanceTypeLabel: "Не удалось определить",
            saveDaysRaw: "—",
            ordinarySleep: .unknown,
            preciseSleep: .unknown,
            stress: .unknown,
            hrv: .unknown,
            autoMonitoring: .unknown,
            autoMonitRows: [],
            autoMonitNote: "Часы не авторизованы"
        )
        snapshot = snap
        log(snap)
    }

    private func publishUnavailable(reason: String) {
        publishDisconnected()
        logLine("unavailable reason=\(reason)")
    }

    // MARK: - Logging / report (no passwords, tokens, MAC, personal profile)

    private func log(_ snap: Snapshot) {
        logLine("capturedAt=\(ISO8601DateFormatter().string(from: snap.capturedAt))")
        logLine("connectionReady=\(snap.connectionReady)")
        logLine("modelName=\(snap.modelName)")
        logLine("deviceVersion=\(snap.deviceVersion)")
        logLine("CPUType=\(snap.cpuTypeRaw) label=\(snap.cpuTypeLabel)")
        logLine("sleepType=\(snap.sleepTypeRaw)")
        logLine("stressType=\(snap.stressTypeRaw)")
        logLine("hrvType=\(snap.hrvTypeRaw)")
        logLine("hrvSupportAllDay=\(snap.hrvSupportAllDayRaw)")
        logLine("healthGlanceType=\(snap.healthGlanceTypeRaw) label=\(snap.healthGlanceTypeLabel)")
        logLine("saveDays=\(snap.saveDaysRaw)")
        logLine("ordinarySleep=\(snap.ordinarySleep.rawValue)")
        logLine("preciseSleep=\(snap.preciseSleep.rawValue)")
        logLine("stress=\(snap.stress.rawValue)")
        logLine("hrv=\(snap.hrv.rawValue)")
        logLine("autoMonitoring=\(snap.autoMonitoring.rawValue) note=\(snap.autoMonitNote)")
        for row in snap.autoMonitRows {
            logLine("autoMonit type=\(row.typeName) raw=\(row.typeRaw) on=\(row.isOn) intervalMin=\(row.intervalMinutes) start=\(row.startTime) end=\(row.endTime) range=\(row.supportsRangeTime)")
        }
    }

    private func logLine(_ message: String) {
        print("\(logPrefix) \(message)")
    }

    private func reportText(_ snap: Snapshot) -> String {
        var lines: [String] = [
            "TAMYRFLOW_DIAGNOSTICS",
            "capturedAt=\(ISO8601DateFormatter().string(from: snap.capturedAt))",
            "connectionReady=\(snap.connectionReady)",
            "modelName=\(snap.modelName)",
            "deviceVersion=\(snap.deviceVersion)",
            "CPUType=\(snap.cpuTypeRaw) (\(snap.cpuTypeLabel))",
            "sleepType=\(snap.sleepTypeRaw)",
            "stressType=\(snap.stressTypeRaw)",
            "hrvType=\(snap.hrvTypeRaw)",
            "hrvSupportAllDay=\(snap.hrvSupportAllDayRaw)",
            "healthGlanceType=\(snap.healthGlanceTypeRaw) (\(snap.healthGlanceTypeLabel))",
            "saveDays=\(snap.saveDaysRaw)",
            "ordinarySleep=\(snap.ordinarySleep.rawValue)",
            "preciseSleep=\(snap.preciseSleep.rawValue)",
            "stress=\(snap.stress.rawValue)",
            "hrv=\(snap.hrv.rawValue)",
            "autoMonitoring=\(snap.autoMonitoring.rawValue)",
            "autoMonitNote=\(snap.autoMonitNote)"
        ]
        for row in snap.autoMonitRows {
            lines.append(
                "autoMonit \(row.typeName) raw=\(row.typeRaw) on=\(row.isOn) intervalMin=\(row.intervalMinutes) \(row.startTime)-\(row.endTime) range=\(row.supportsRangeTime)"
            )
        }
        lines.append(contentsOf: SDKRuntimeDiagnostics.reportLines())
        return lines.joined(separator: "\n")
    }
}
#endif
