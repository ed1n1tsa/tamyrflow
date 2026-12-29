#if TAMYRFLOW_BETA
import Foundation
import VeepooBleSDK

/// Reads step blocks already stored by the SDK. Does not send a Bluetooth command.
enum DashboardStepLocalReader {
    static func blocks(on day: Date, tableID: String, calendar: Calendar = .current) -> [DashboardStepBlock] {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        let key = formatter.string(from: day)
        var rows: NSDictionary?
        let ok = TFTryObjC {
            rows = VPDataBaseOperation.veepooSDKGetOriginalData(withDate: key, andTableID: tableID) as NSDictionary?
        }
        guard ok, let rows else { return [] }
        let start = calendar.startOfDay(for: day)
        var result: [DashboardStepBlock] = []
        for (rawKey, rawValue) in rows {
            guard let dict = rawValue as? NSDictionary else { continue }
            let time = String(describing: rawKey)
            let parts = time.split(separator: ":")
            guard parts.count >= 2, let hour = Int(parts[0]), let minute = Int(parts[1]) else { continue }
            guard let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start) else { continue }
            let steps = number(dict["stepValue"])
            result.append(DashboardStepBlock(date: date, steps: steps))
        }
        return result
    }

    private static func number(_ raw: Any?) -> Double? {
        if let value = raw as? NSNumber { return value.doubleValue }
        if let value = raw as? String { return Double(value) }
        return nil
    }
}
#endif
