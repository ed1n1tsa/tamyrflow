#if DEBUG
import Combine
import Foundation
import UIKit
import VeepooBleSDK

/// DEBUG-only sleep probe. Does not disable TFAccurateSleepCrashGuard, does not call AllData,
/// and does not start `veepooSDK_readSleepData` while the accurate-sleep parser is stubbed.
@MainActor
final class WatchSleepDiagnostics: ObservableObject {
    static let shared = WatchSleepDiagnostics()

    enum Outcome: String {
        case idle = "Не запускалось"
        case blocked = "Чтение с часов заблокировано защитой от вылета"
        case noRecords = "Записей нет"
        case sdkError = "Ошибка SDK"
        case timeout = "Таймаут"
        case unsupported = "Не поддерживается"
        case disconnected = "Часы отключены"
        case records = "Записи найдены в локальной БД SDK"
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
    @Published var selectedDate: Date = Calendar.current.startOfDay(for: Date())

    private weak var bleService: BleService?
    private let logPrefix = "[TAMYRFLOW_DIAGNOSTICS]"

    private init() {}

    func attach(bleService: BleService) {
        self.bleService = bleService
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

        // Watch fetch is intentionally not started:
        // readSleepData -> handleOneDayAllSleepData -> handleAccurateSleepData
        // -> modelWithAccurateSleepData, which the crash guard stubs and which
        // previously threw -[NSString year] / hour.
        let db = readAccurateSleepFromSDKDatabase(dayOffset: offset, tableID: model.deviceAddress)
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
                detail: "Показаны только уже сохранённые модели. Запрос сна с часов не отправлялся.",
                date: dateText,
                offset: offset,
                segments: segments,
                source: "VPDataBaseOperation.veepooSDKGetAccurateSleepData"
            )
        case .empty:
            publish(
                outcome: .blocked,
                detail: "Локальная БД SDK пуста. Чтение сна с ET488 не запускалось: crash guard отбрасывает разбор accurate-sleep, повторный вызов парсера ранее давал -[NSString year]/hour.",
                date: dateText,
                offset: offset,
                segments: [],
                source: "SDK DB empty; BLE sleep read not started"
            )
        }
    }

    func copyReportToPasteboard() {
        guard let report else { return }
        UIPasteboard.general.string = reportText(report)
        log("sleep_report_copied outcome=\(report.outcome.rawValue) segments=\(report.segmentCount)")
    }

    // MARK: - Safe DB read only

    private enum DBRead {
        case empty
        case records([Segment])
        case sdkError(String)
    }

    private func readAccurateSleepFromSDKDatabase(dayOffset: Int, tableID: String?) -> DBRead {
        let mac = tableID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !mac.isEmpty else { return .sdkError("Нет tableID для чтения БД SDK") }
        let dateStr = Self.dayString(Calendar.current.date(byAdding: .day, value: -dayOffset, to: Date()) ?? Date())

        var segments: [Segment] = []
        var caught = false
        let ok = TFTryObjC {
            let raw = VPDataBaseOperation.veepooSDKGetAccurateSleepData(withDate: dateStr, andTableID: mac)
            let models: [VPAccurateSleepModel]
            if let typed = raw as? [VPAccurateSleepModel] {
                models = typed
            } else if let arr = raw as? NSArray {
                models = arr.compactMap { $0 as? VPAccurateSleepModel }
            } else {
                models = []
            }
            segments = models.enumerated().map { index, model in
                Self.segment(from: model, index: index, fallbackDate: dateStr)
            }
        }
        if !ok { caught = true }
        if caught { return .sdkError("TFTryObjC поймал исключение при чтении accurate-sleep из БД SDK") }
        return segments.isEmpty ? .empty : .records(segments)
    }

    private static func segment(from model: VPAccurateSleepModel, index: Int, fallbackDate: String) -> Segment {
        let line = model.sleepLine?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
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
        // Status only. Do not persist raw sleep samples in logs.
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
            lines.append("segment[\(index)] date=\(segment.sleepDate) fallAsleep=\(segment.fallAsleep) wake=\(segment.wake) totalMin=\(segment.totalMinutes) deep=\(segment.deepMinutes) light=\(segment.lightMinutes) rem=\(segment.remMinutes) awake=\(segment.awakeMinutes) minuteCurve=\(segment.hasMinuteCurve)")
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
