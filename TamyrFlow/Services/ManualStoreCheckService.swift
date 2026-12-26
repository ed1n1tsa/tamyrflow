#if TAMYRFLOW_BETA
import Combine
import Foundation
import VeepooBleSDK

/// Experiment: asks the watch for its separate store of manual measurements.
///
/// Runs only from a Settings button. Its records are counted for the report and never shown or uploaded.
/// The official 2.2.121.15 SDK expects this store only for `temperatureType` 6 and `bloodPressureType` 3 or 4.
@MainActor
final class ManualStoreCheckService: ObservableObject {
    static let shared = ManualStoreCheckService()

    enum Result: String {
        case data = "Data"
        case empty = "Empty"
        case timeout = "Timeout"
        case failed = "Failed"
        case disconnected = "Disconnected"
    }

    private struct Answer {
        var name: String
        var result: Result
        var durationMs = 0
        var byteCount = 0
        var reply = ManualStoreParser.Reply()
    }

    @Published private(set) var isRunning = false
    private(set) var refusal: String?
    private(set) var finishedAt: Date?
    private var answers: [Answer] = []
    private weak var ble: BleService?
    private weak var health: VeepooHealthService?

    var foundRecords: Int { answers.map(\.reply.records.count).reduce(0, +) }

    func attach(ble: BleService, health: VeepooHealthService) {
        self.ble = ble
        self.health = health
    }

    func run() async {
        guard !isRunning else { return }
        isRunning = true
        refusal = nil
        answers = []
        defer {
            finishedAt = Date()
            isRunning = false
        }
        guard let ble, ble.isWatchSessionReady else { return refusal = "not_verified" }
        guard let health, !health.isExclusiveMeasuring, health.operation == .idle else { return refusal = "manual_measure_active" }
        guard WatchBleGate.acquire(.manualStoreCheck) else { return refusal = "watch_busy" }
        defer { WatchBleGate.release(.manualStoreCheck) }

        let requests: [(String, UInt)] = [
            ("heart_rate", ManualStoreParser.Kind.heartRate.requestMask),
            ("temperature", ManualStoreParser.Kind.temperature.requestMask),
            ("spo2", ManualStoreParser.Kind.bloodOxygen.requestMask),
            ("blood_pressure", ManualStoreParser.Kind.bloodPressure.requestMask),
            ("all_types", 0xFFFF_FFFF)
        ]
        for (name, mask) in requests {
            guard ble.isWatchSessionReady else {
                answers.append(Answer(name: name, result: .disconnected))
                continue
            }
            answers.append(await request(name: name, mask: mask))
        }
    }

    func reportLines() -> [String] {
        var lines = ["manualStoreCheck:"]
        guard let finishedAt else { return lines + ["status=not_run"] }
        lines.append("finishedAt=\(ISO8601DateFormatter().string(from: finishedAt)) refusal=\(refusal ?? "none")")
        if let model = ble?.connectedDevice {
            lines.append("officialSupport temperature=\(model.temperatureType == 6 ? "yes" : "no") blood_pressure=\([3, 4].contains(model.bloodPressureType) ? "yes" : "no") heart_rate=unknown spo2=unknown")
        }
        for answer in answers {
            let groups = answer.reply.groupTypes.map(String.init).joined(separator: "+")
            let newest = answer.reply.records.map(\.timestamp).max()
                .map { "\(Int(Date().timeIntervalSince1970 - Double($0)) / 60)" } ?? "none"
            lines.append("\(answer.name) result=\(answer.result.rawValue) durationMs=\(answer.durationMs) replyBytes=\(answer.byteCount) replyGroups=\(groups.isEmpty ? "none" : groups) records=\(answer.reply.records.count) newestAgeMin=\(newest) rejected=\(WatchHistoryLogic.summary(answer.reply.rejected))")
        }
        return lines
    }

    /// The SDK calls back with nil both when the store is empty and after its own 5 s timeout,
    /// so the elapsed time tells them apart.
    private func request(name: String, mask: UInt) async -> Answer {
        let startedAt = Date()
        guard let manager = VPBleCentralManage.sharedBleManager()?.peripheralManage,
              manager.responds(to: NSSelectorFromString("readManualTestDataWithTimestamp:dataType:result:")) else {
            return Answer(name: name, result: .failed)
        }
        return await withCheckedContinuation { (continuation: CheckedContinuation<Answer, Never>) in
            var resumed = false
            let finish: (Answer) -> Void = { answer in
                guard !resumed else { return }
                resumed = true
                var answer = answer
                answer.durationMs = Int(Date().timeIntervalSince(startedAt) * 1000)
                continuation.resume(returning: answer)
            }
            let started = TFTryObjC {
                manager.readManualTestData(withTimestamp: 0, dataType: VPManualTestDataType(rawValue: mask)) { model in
                    Task { @MainActor in
                        guard let model else {
                            finish(Answer(name: name, result: Date().timeIntervalSince(startedAt) >= 4 ? .timeout : .empty))
                            return
                        }
                        guard let data = Self.replyData(of: model) else {
                            finish(Answer(name: name, result: .failed))
                            return
                        }
                        let reply = ManualStoreParser.parse(data)
                        finish(Answer(name: name, result: reply.records.isEmpty ? .empty : .data, byteCount: data.count, reply: reply))
                    }
                }
            }
            guard started else {
                finish(Answer(name: name, result: .failed))
                return
            }
            Task {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                finish(Answer(name: name, result: .timeout))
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
}
#endif
