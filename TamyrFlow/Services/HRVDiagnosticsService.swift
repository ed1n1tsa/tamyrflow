#if TAMYRFLOW_BETA
import Foundation
import VeepooBleSDK

/// Reads HRV and stress the SDK already stored for the paired watch.
/// Sends nothing to the watch, starts no measurement or sync, and keeps nothing on disk.
@MainActor
enum HRVDiagnosticsService {
    static func read(ble: BleService, now: Date = Date()) -> HRVDiagnosticsSnapshot {
        guard ble.isSDKConfigured else { return HRVDiagnosticsSnapshot(source: .sdkNotReady, readAt: now) }
        let model = ble.isWatchSessionReady ? ble.connectedDevice : nil
        let connectedAddress = model?.deviceAddress?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let pairedAddress = ble.pairedDeviceAddress?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let tableID = connectedAddress.isEmpty ? pairedAddress : connectedAddress
        guard !tableID.isEmpty else { return HRVDiagnosticsSnapshot(source: .noDevice, readAt: now) }

        var snapshot = HRVDiagnosticsSnapshot(source: connectedAddress.isEmpty ? .paired : .connected, readAt: now)
        if let model { snapshot.capabilities = capabilities(model) }

        let calendar = HRVDiagnosticsLogic.calendar()
        var hrvDays: [(start: Date, rows: [[String: Any]])] = []
        var stressDays: [[[String: Any]]] = []
        for offset in 0..<HRVDiagnosticsLogic.dayCount(saveDays: snapshot.capabilities.saveDays) {
            let start = HRVDiagnosticsLogic.dayStart(offset: offset, now: now, calendar: calendar)
            let key = HRVDiagnosticsLogic.dayKey(start, calendar: calendar)
            var hrv: [[String: Any]] = []
            var original: [[String: Any]] = []
            let ok = TFTryObjC {
                let rows = VPDataBaseOperation.veepooSDKGetDeviceHrvData(withDate: key, andTableID: tableID) as NSArray?
                let blocks = VPDataBaseOperation.veepooSDKGetOriginalData(withDate: key, andTableID: tableID) as NSDictionary?
                hrv = (rows ?? []).compactMap(dictionary)
                original = (blocks?.allValues ?? []).compactMap(dictionary)
            }
            guard ok else {
                snapshot.source = .readFailed
                return snapshot
            }
            hrvDays.append((start, hrv))
            stressDays.append(original)
        }
        snapshot.hrv = HRVDiagnosticsLogic.summarize(hrvDays, now: now, calendar: calendar)
        snapshot.stress = HRVDiagnosticsLogic.summarizeStress(stressDays)
        return snapshot
    }

    /// HRV records of the watch with this address. Nil when the database could not be read.
    static func readHRV(tableID: String, saveDays: Int?, now: Date, calendar: Calendar) -> HRVDiagnosticsLogic.Summary? {
        var days: [(start: Date, rows: [[String: Any]])] = []
        for offset in 0..<HRVDiagnosticsLogic.dayCount(saveDays: saveDays) {
            let start = HRVDiagnosticsLogic.dayStart(offset: offset, now: now, calendar: calendar)
            let key = HRVDiagnosticsLogic.dayKey(start, calendar: calendar)
            var rows: [[String: Any]] = []
            let ok = TFTryObjC {
                let stored = VPDataBaseOperation.veepooSDKGetDeviceHrvData(withDate: key, andTableID: tableID) as NSArray?
                rows = (stored ?? []).compactMap(dictionary)
            }
            guard ok else { return nil }
            days.append((start, rows))
        }
        return HRVDiagnosticsLogic.summarize(days, now: now, calendar: calendar)
    }

    private static func dictionary(_ raw: Any) -> [String: Any]? {
        guard let source = raw as? NSDictionary else { return nil }
        var result: [String: Any] = [:]
        for (key, value) in source {
            if let list = value as? NSArray {
                result[String(describing: key)] = Array(list)
            } else {
                result[String(describing: key)] = value
            }
        }
        return result
    }

    private static func capabilities(_ model: VPPeripheralModel) -> HRVDiagnosticsSnapshot.Capabilities {
        var c = HRVDiagnosticsSnapshot.Capabilities()
        // Each flag is known only once its capability packet has arrived.
        let first: Data? = model.deviceFuctionData
        let second: Data? = model.deviceFuctionDataTwo
        let third: Data? = model.deviceFuctionDataThird
        let fourth: Data? = model.deviceFuctionDataFour
        let fifth: Data? = model.deviceFuctionDataFive
        c.fatigueFlag = HRVDiagnosticsLogic.fatigueFlag(first)
        if let second, second.count == 20 {
            c.hrvType = model.hrvType
            c.hrvSupportAllDayRaw = model.hrvSupportAllDay
            c.ecgType = model.ecgType
            c.fiveProtocolType = model.fiveProtocolType
            c.saveDays = Int(model.saveDays)
        }
        if let third, third.count == 20 {
            c.stressType = Int(model.stressType)
            c.metType = Int(model.metType)
        }
        if let fourth, fourth.count == 20 {
            c.healthGlanceType = Int(model.healthGlanceType)
            c.funcAssessmentType = Int(model.funcAssessmentType.rawValue)
        }
        if let fifth, fifth.count == 20 {
            c.gsrType = model.gsrType
        }
        c.hrvSwitch = state(13, model)
        c.stressSwitch = state(29, model)
        c.ppgSwitch = state(17, model)
        c.hrSwitch = state(5, model)
        return c
    }

    private static func state(_ type: Int, _ model: VPPeripheralModel) -> WatchMonitoringLogic.SwitchState {
        let place = WatchMonitoringLogic.position(ofSwitch: type)
        let packet: Data? = place.secondPacket ? model.deviceSwitchTwoData : model.deviceSwitchData
        return WatchMonitoringLogic.state(packet: packet, index: place.index)
    }
}
#endif
