#if DEBUG
import Combine
import Foundation
import UIKit
import VeepooBleSDK

/// DEBUG-only sleep probe.
/// Local DB read stays available. Watch read runs only from the explicit button,
/// only in DebugObjC, and only while the accurate-sleep parse gate is open.
@MainActor
final class WatchSleepDiagnostics: ObservableObject {
    static let shared = WatchSleepDiagnostics()

    enum Outcome: String {
        case idle = "Не запускалось"
        case blocked = "Чтение с часов заблокировано защитой от вылета"
        case refused = "Проверка перед чтением не пройдена"
        case noRecords = "Записей нет"
        case sdkError = "Ошибка SDK"
        case timeout = "Таймаут"
        case unsupported = "Не поддерживается"
        case disconnected = "Часы отключены"
        case records = "Записи найдены в локальной БД SDK"
        case watchRecords = "Данные сна получены с часов"
    }

    struct Segment: Equatable, Identifiable {
        let id: String
        let sleepDate: String
        let fallAsleep: String
        let wake: String
        let totalMinutes: String
        let deepMinutes: String
        let lightMinutes: String
        let remMinutes: String
        let awakeMinutes: String
        let awakeCount: String
        let minuteCurve: String
        let hasMinuteCurve: Bool
    }

    struct Report: Equatable {
        var outcome: Outcome
        var detail: String
        var selectedDate: String
        var dayOffset: Int
        var segmentCount: Int
        var source: String
        var segments: [Segment]
    }

    @Published private(set) var report: Report?
    @Published private(set) var isReading = false
    @Published private(set) var readProgress = ""
    @Published var selectedDate: Date = Calendar.current.startOfDay(for: Date())

    private weak var bleService: BleService?
    private var connectionCancellable: AnyCancellable?
    private let logPrefix = "[TAMYRFLOW_DIAGNOSTICS]"
    private let allDataTimeoutSeconds: UInt64 = 60

    private var readGeneration = 0
    private var allDataContinuation: CheckedContinuation<AllDataWait, Never>?
    private var timeoutTask: Task<Void, Never>?

    private init() {}

    func attach(bleService: BleService) {
        self.bleService = bleService
        connectionCancellable = bleService.$connectionStatus
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] status in
                guard let self, self.isReading else { return }
                if status != .verified {
                    self.finishAllDataWait(.disconnected)
                }
            }
    }

    var availableDates: [Date] {
        let saveDays = Int(bleService?.connectedDevice?.saveDays ?? 0)
        // Header: dayNumber cannot be greater than saveDays, so offsets are 0...saveDays.
        let lastOffset = max(saveDays, 0)
        let cal = Calendar.current
        let today = cal.startOfDay(for: Date())
        return (0...lastOffset).compactMap { cal.date(byAdding: .day, value: -$0, to: today) }
    }

    func readSelectedDay() async {
        guard !isReading else { return }
        isReading = true
        readProgress = ""
        defer { isReading = false }

        let dateText = Self.dayString(selectedDate)
        let offset = Self.dayOffset(for: selectedDate)

        guard let ble = bleService, ble.isSDKConfigured, ble.connectionStatus == .verified,
              let model = ble.connectedDevice else {
            publish(outcome: .disconnected, detail: "Часы не авторизованы", date: dateText, offset: offset, segments: [], source: "нет")
            return
        }

        let sleepType = model.sleepType
        if sleepType != 1 && sleepType != 3 {
            publish(
                outcome: .unsupported,
                detail: "sleepType=\(sleepType). Точный сон по VPPeripheralModel: 1/3.",
                date: dateText,
                offset: offset,
                segments: [],
                source: "нет"
            )
            return
        }

        let saveDays = Int(model.saveDays)
        if offset < 0 || (saveDays > 0 && offset > saveDays) {
            publish(
                outcome: .noRecords,
                detail: "Дата вне saveDays=\(saveDays)",
                date: dateText,
                offset: offset,
                segments: [],
                source: "нет"
            )
            return
        }

        let db = readAccurateSleepFromSDKDatabase(dateText: dateText, tableID: model.deviceAddress)
        guard ble.connectionStatus == .verified else {
            publish(outcome: .disconnected, detail: "Часы отключились во время чтения БД", date: dateText, offset: offset, segments: [], source: "нет")
            return
        }

        switch db {
        case .sdkError(let message):
            publish(outcome: .sdkError, detail: message, date: dateText, offset: offset, segments: [], source: "SDK DB")
        case .records(let segments):
            publish(
                outcome: .records,
                detail: "Показаны только уже сохранённые модели. Запрос сна с часов этой кнопкой не отправлялся.",
                date: dateText,
                offset: offset,
                segments: segments,
                source: "VPDataBaseOperation.veepooSDKGetAccurateSleepData"
            )
        case .empty:
            publish(
                outcome: .blocked,
                detail: "Локальная БД SDK пуста. Эта кнопка часы не читает. Для чтения с часов используйте «Прочитать сон с часов».",
                date: dateText,
                offset: offset,
                segments: [],
                source: "SDK DB empty; BLE sleep read not started"
            )
        }
    }

    /// Controlled watch read. Does not run on connect. Product AllData stays blocked.
    func readSleepFromWatch() async {
        guard !isReading else { return }
        isReading = true
        readProgress = "Проверка перед чтением"
        defer {
            timeoutTask?.cancel()
            timeoutTask = nil
            TFEndControlledAccurateSleepParse()
            isReading = false
            readProgress = ""
        }

        let dateText = Self.dayString(selectedDate)
        let offset = Self.dayOffset(for: selectedDate)
        readGeneration += 1
        let generation = readGeneration

        let runtime = SDKRuntimeDiagnostics.probe()
        guard runtime.objcFlagCompiled, runtime.buildConfiguration == "DebugObjC" else {
            publish(
                outcome: .refused,
                detail: "Нужна конфигурация DebugObjC. Сейчас \(runtime.buildConfiguration).",
                date: dateText,
                offset: offset,
                segments: [],
                source: "нет"
            )
            return
        }

        guard runtime.allPresent, TFNSStringTimeCategoryMethodsAvailable() else {
            publish(
                outcome: .refused,
                detail: "Не все методы NSString(Time) доступны. Чтение с часов не запускалось.",
                date: dateText,
                offset: offset,
                segments: [],
                source: "нет"
            )
            return
        }

        guard let ble = bleService, ble.isSDKConfigured, ble.connectionStatus == .verified,
              let model = ble.connectedDevice else {
            publish(outcome: .disconnected, detail: "Часы не подключены или не авторизованы", date: dateText, offset: offset, segments: [], source: "нет")
            return
        }

        let sleepType = model.sleepType
        guard sleepType == 1 else {
            publish(
                outcome: .unsupported,
                detail: "Нужен sleepType == 1. Сейчас sleepType=\(sleepType).",
                date: dateText,
                offset: offset,
                segments: [],
                source: "нет"
            )
            return
        }

        let saveDays = Int(model.saveDays)
        if offset < 0 || (saveDays > 0 && offset > saveDays) {
            publish(
                outcome: .noRecords,
                detail: "Дата вне saveDays=\(saveDays)",
                date: dateText,
                offset: offset,
                segments: [],
                source: "нет"
            )
            return
        }

        guard let manager = VPPeripheralManage.shareVPPeripheralManager() else {
            publish(outcome: .sdkError, detail: "VPPeripheralManage недоступен", date: dateText, offset: offset, segments: [], source: "нет")
            return
        }

        guard TFBeginControlledAccurateSleepParse() else {
            publish(
                outcome: .refused,
                detail: "Crash guard не открыл разбор сна: методы NSString(Time) или исходные обработчики недоступны.",
                date: dateText,
                offset: offset,
                segments: [],
                source: "нет"
            )
            return
        }

        readProgress = "AllData: чтение с часов"
        log("watch_sleep_read_start dayOffset=\(offset) sleepType=\(sleepType)")
        let wait = await waitForAllData(manager: manager, generation: generation)

        guard generation == readGeneration else { return }

        if ble.connectionStatus != .verified || wait == .disconnected {
            publish(
                outcome: .disconnected,
                detail: "Часы отключились во время чтения сна",
                date: dateText,
                offset: offset,
                segments: [],
                source: "VPPeripheralManage.veepooSdkStartReadDeviceAllData"
            )
            return
        }

        // Gate stays open until defer, so a late sleep packet can still be parsed
        // before the DB read. Non-sleep handlers remain dropped for the whole test.
        let db = readAccurateSleepFromSDKDatabase(dateText: dateText, tableID: model.deviceAddress)

        switch wait {
        case .disconnected:
            publish(outcome: .disconnected, detail: "Часы отключились во время чтения сна", date: dateText, offset: offset, segments: [], source: "VPPeripheralManage.veepooSdkStartReadDeviceAllData")
        case .sdkError(let message):
            publish(outcome: .sdkError, detail: message, date: dateText, offset: offset, segments: [], source: "VPPeripheralManage.veepooSdkStartReadDeviceAllData")
        case .timeout:
            switch db {
            case .records(let segments):
                publish(
                    outcome: .timeout,
                    detail: "AllData не завершился за \(allDataTimeoutSeconds) с. Ниже только то, что успело попасть в БД SDK. Обработчики HRV и других day-dump оставались закрыты, поэтому AllData мог остановиться после сна.",
                    date: dateText,
                    offset: offset,
                    segments: segments,
                    source: "таймаут AllData; затем VPDataBaseOperation.veepooSDKGetAccurateSleepData"
                )
            case .empty:
                publish(
                    outcome: .timeout,
                    detail: "AllData не завершился за \(allDataTimeoutSeconds) с, записей сна в БД SDK нет.",
                    date: dateText,
                    offset: offset,
                    segments: [],
                    source: "VPPeripheralManage.veepooSdkStartReadDeviceAllData"
                )
            case .sdkError(let message):
                publish(outcome: .sdkError, detail: message, date: dateText, offset: offset, segments: [], source: "SDK DB")
            }
        case .complete:
            switch db {
            case .sdkError(let message):
                publish(outcome: .sdkError, detail: message, date: dateText, offset: offset, segments: [], source: "SDK DB")
            case .empty:
                publish(
                    outcome: .noRecords,
                    detail: "AllData завершился, но за выбранную дату в БД SDK нет сегментов точного сна.",
                    date: dateText,
                    offset: offset,
                    segments: [],
                    source: "VPPeripheralManage.veepooSdkStartReadDeviceAllData → VPDataBaseOperation.veepooSDKGetAccurateSleepData"
                )
            case .records(let segments):
                publish(
                    outcome: .watchRecords,
                    detail: "Сегменты прочитаны с часов через AllData и взяты из БД SDK за выбранную дату. Показатели не вычислялись.",
                    date: dateText,
                    offset: offset,
                    segments: segments,
                    source: "часы ET488 → VPPeripheralManage.veepooSdkStartReadDeviceAllData → VPDataBaseOperation.veepooSDKGetAccurateSleepData"
                )
            }
        }
    }

    func copyReportToPasteboard() {
        guard let report else { return }
        UIPasteboard.general.string = reportText(report)
        log("sleep_report_copied outcome=\(report.outcome.rawValue) segments=\(report.segmentCount)")
    }

    // MARK: - AllData wait

    private enum AllDataWait: Equatable {
        case complete
        case timeout
        case disconnected
        case sdkError(String)
    }

    private func waitForAllData(manager: VPPeripheralManage, generation: Int) async -> AllDataWait {
        await withCheckedContinuation { continuation in
            allDataContinuation = continuation
            timeoutTask?.cancel()
            timeoutTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: (self?.allDataTimeoutSeconds ?? 60) * 1_000_000_000)
                guard !Task.isCancelled else { return }
                await MainActor.run {
                    guard let self, self.readGeneration == generation else { return }
                    self.finishAllDataWait(.timeout)
                }
            }

            let started = TFTryObjC {
                manager.veepooSdkStartReadDeviceAllData { [weak self] (state: VPReadDeviceBaseDataState, totalDay: UInt, currentDay: UInt, progress: UInt) in
                    Task { @MainActor in
                        guard let self, self.readGeneration == generation else { return }
                        self.readProgress = "AllData: день \(currentDay)/\(totalDay), \(progress)%"
                        switch state.rawValue {
                        case 2:
                            self.finishAllDataWait(.complete)
                        case 3:
                            self.finishAllDataWait(.sdkError("SDK вернул VPReadDeviceBaseDataInvalid"))
                        default:
                            break
                        }
                    }
                }
            }
            if !started {
                finishAllDataWait(.sdkError("TFTryObjC поймал исключение при запуске AllData"))
            }
        }
    }

    private func finishAllDataWait(_ result: AllDataWait) {
        guard let continuation = allDataContinuation else { return }
        allDataContinuation = nil
        timeoutTask?.cancel()
        timeoutTask = nil
        continuation.resume(returning: result)
    }

    // MARK: - SDK DB

    private enum DBRead {
        case empty
        case records([Segment])
        case sdkError(String)
    }

    private func readAccurateSleepFromSDKDatabase(dateText: String, tableID: String?) -> DBRead {
        let mac = tableID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !mac.isEmpty else { return .sdkError("Нет tableID для чтения БД SDK") }

        var segments: [Segment] = []
        var caught = false
        let ok = TFTryObjC {
            let raw = VPDataBaseOperation.veepooSDKGetAccurateSleepData(withDate: dateText, andTableID: mac)
            let models: [VPAccurateSleepModel]
            if let typed = raw as? [VPAccurateSleepModel] {
                models = typed
            } else if let arr = raw as? NSArray {
                models = arr.compactMap { $0 as? VPAccurateSleepModel }
            } else {
                models = []
            }
            segments = models.enumerated().map { index, model in
                Self.segment(from: model, index: index, fallbackDate: dateText)
            }
        }
        if !ok { caught = true }
        if caught { return .sdkError("TFTryObjC поймал исключение при чтении accurate-sleep из БД SDK") }
        return segments.isEmpty ? .empty : .records(segments)
    }

    private static func segment(from model: VPAccurateSleepModel, index: Int, fallbackDate: String) -> Segment {
        let line = model.sleepLine.trimmingCharacters(in: .whitespacesAndNewlines)
        return Segment(
            id: "\(fallbackDate)-\(index)",
            sleepDate: fallbackDate,
            fallAsleep: display(model.sleepTime),
            wake: display(model.wakeTime),
            totalMinutes: display(model.sleepDuration),
            deepMinutes: display(model.deepDuration),
            lightMinutes: display(model.lightDuration),
            remMinutes: display(model.otherDuration),
            awakeMinutes: display(model.getUpDuration),
            awakeCount: display(model.getUpTimes),
            minuteCurve: line,
            hasMinuteCurve: !line.isEmpty
        )
    }

    private static func display(_ value: String?) -> String {
        let trimmed = value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? "—" : trimmed
    }

    private func publish(
        outcome: Outcome,
        detail: String,
        date: String,
        offset: Int,
        segments: [Segment],
        source: String
    ) {
        let report = Report(
            outcome: outcome,
            detail: detail,
            selectedDate: date,
            dayOffset: offset,
            segmentCount: segments.count,
            source: source,
            segments: segments
        )
        self.report = report
        log("sleep_diag outcome=\(outcome.rawValue) dayOffset=\(offset) segments=\(segments.count)")
    }

    private func reportText(_ report: Report) -> String {
        var lines = [
            "TAMYRFLOW_SLEEP_DIAGNOSTICS",
            "outcome=\(report.outcome.rawValue)",
            "detail=\(report.detail)",
            "selectedDate=\(report.selectedDate)",
            "dayOffset=\(report.dayOffset)",
            "segmentCount=\(report.segmentCount)",
            "source=\(report.source)"
        ]
        for (index, segment) in report.segments.enumerated() {
            lines.append("segment[\(index)] date=\(segment.sleepDate) fallAsleep=\(segment.fallAsleep) wake=\(segment.wake) totalMin=\(segment.totalMinutes) deep=\(segment.deepMinutes) light=\(segment.lightMinutes) rem=\(segment.remMinutes) awakeMin=\(segment.awakeMinutes) awakeCount=\(segment.awakeCount) minuteCurve=\(segment.hasMinuteCurve ? "yes" : "no")")
            if segment.hasMinuteCurve {
                lines.append("segment[\(index)] sleepLine=\(segment.minuteCurve)")
            }
        }
        return lines.joined(separator: "\n")
    }

    private func log(_ message: String) {
        print("\(logPrefix) \(message)")
    }

    private static func dayString(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = Calendar.current.timeZone
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private static func dayOffset(for date: Date) -> Int {
        let cal = Calendar.current
        let start = cal.startOfDay(for: date)
        let today = cal.startOfDay(for: Date())
        return cal.dateComponents([.day], from: start, to: today).day ?? 0
    }
}
#endif
