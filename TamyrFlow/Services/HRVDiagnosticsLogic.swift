import Foundation

/// Reads what the SDK stored in `hrv_table` and the `stress` field of `original_table`.
///
/// `hrvValue` is the SDK's own metric: the mean absolute difference of neighbouring RR intervals in ms.
/// It is neither RMSSD nor SDNN. Stress is only counted as the watch sent it and is never derived.
enum HRVDiagnosticsLogic {
    /// `parseBlockHRVDataWithBlockModel:` of 2.2.69.15 writes 0 when it found no RR pair and folds
    /// anything above 210 back into 0...210. The official demo marks 255 as invalid.
    static let validRange = 1.0...210.0
    /// The SDK's night window for HRV is 00:00–08:00.
    static let nightEndHour = 8
    static let knownKeys: Set<String> = ["time", "hrvValue", "hearts", "testType", "protocolType", "temp1"]

    enum Value: Equatable {
        case valid(Double)
        case zero
        case invalid255
        case outOfRange
        case unreadable
    }

    struct Record: Equatable {
        let date: Date
        let value: Double
        let hour: Int
    }

    struct Day: Equatable {
        let start: Date
        var rows = 0
        var valid = 0
    }

    struct Summary: Equatable {
        /// Today first.
        var days: [Day] = []
        /// Oldest first.
        var records: [Record] = []
        var zero = 0
        var invalid255 = 0
        var outOfRange = 0
        var unreadable = 0
        var duplicates = 0
        var invalidTimestamp = 0
        var rowsWithRR = 0
        var protocolTypes: Set<Int> = []
        var testTypes: [String: Int] = [:]
        var keys: Set<String> = []
        var otherKeys = 0

        var rows: Int { days.reduce(0) { $0 + $1.rows } }
        var first: Record? { records.first }
        var last: Record? { records.last }
        var minimum: Double? { records.map(\.value).min() }
        var maximum: Double? { records.map(\.value).max() }
        var average: Double? {
            records.isEmpty ? nil : records.reduce(0) { $0 + $1.value } / Double(records.count)
        }
        var hours: [Int] { Set(records.map(\.hour)).sorted() }
        var nightCount: Int { records.filter { $0.hour < nightEndHour }.count }
        var dayCount: Int { records.count - nightCount }
        var usualInterval: Int? { WatchHistoryLogic.usualInterval(records.map(\.date)) }
    }

    struct StressSummary: Equatable {
        /// Blocks that carry the `stress` key, today first.
        var rowsByDay: [Int] = []
        var nonZero = 0
        var unreadable = 0
        var outOfRange = 0
        var blocksRead = 0

        var rows: Int { rowsByDay.reduce(0, +) }
    }

    // MARK: - Fields

    static func number(_ raw: Any?) -> Double? {
        guard let raw, !(raw is NSNull) else { return nil }
        if let text = raw as? String {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, let value = Double(trimmed), value.isFinite else { return nil }
            return value
        }
        if let number = raw as? NSNumber {
            let value = number.doubleValue
            return value.isFinite ? value : nil
        }
        return nil
    }

    static func value(_ raw: Any?) -> Value {
        guard let value = number(raw) else { return .unreadable }
        if value == 0 { return .zero }
        if value == 255 { return .invalid255 }
        return validRange.contains(value) ? .valid(value) : .outOfRange
    }

    /// `HH:mm` of the watch clock on the given day, in the calendar's time zone.
    static func date(_ raw: Any?, dayStart: Date, calendar: Calendar) -> (date: Date, hour: Int)? {
        guard let text = raw as? String else { return nil }
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 || parts.count == 3,
              parts.allSatisfy({ !$0.isEmpty && $0.count <= 2 && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let hour = Int(parts[0]), let minute = Int(parts[1]),
              (0..<24).contains(hour), (0..<60).contains(minute) else { return nil }
        let second = parts.count == 3 ? Int(parts[2]) ?? 0 : 0
        guard (0..<60).contains(second) else { return nil }
        var components = calendar.dateComponents([.year, .month, .day], from: dayStart)
        components.hour = hour
        components.minute = minute
        components.second = second
        guard let date = calendar.date(from: components) else { return nil }
        // A clock time skipped by a daylight saving change does not exist on that day.
        let check = calendar.dateComponents([.hour, .minute], from: date)
        guard check.hour == hour, check.minute == minute else { return nil }
        return (date, hour)
    }

    /// The SDK keys its tables by the Gregorian date of the phone.
    static func calendar(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    static func dayStart(offset: Int, now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -offset, to: today) ?? today
    }

    static func dayKey(_ day: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: day)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    static func stamp(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return dayKey(date, calendar: calendar) + String(format: "T%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// Days to read. Without a connected watch the usual three days are read.
    static func dayCount(saveDays: Int?) -> Int {
        guard let saveDays, saveDays > 0 else { return 3 }
        return min(saveDays, 7)
    }

    // MARK: - HRV

    static func summarize(_ input: [(start: Date, rows: [[String: Any]])], now: Date, calendar: Calendar) -> Summary {
        var summary = Summary()
        var other: Set<String> = []
        for entry in input {
            var day = Day(start: entry.start)
            var byMinute: [Date: Record] = [:]
            for row in entry.rows {
                day.rows += 1
                for key in row.keys {
                    if knownKeys.contains(key) { summary.keys.insert(key) } else { other.insert(key) }
                }
                if let type = number(row["protocolType"]), type >= 0, type < 256 { summary.protocolTypes.insert(Int(type)) }
                if row["testType"] != nil {
                    let test = number(row["testType"]).flatMap { $0 >= 0 && $0 < 256 ? String(Int($0)) : nil } ?? "unknown"
                    summary.testTypes[test, default: 0] += 1
                }
                if hasRR(row["hearts"]) { summary.rowsWithRR += 1 }

                guard let time = date(row["time"], dayStart: entry.start, calendar: calendar),
                      time.date <= now.addingTimeInterval(5 * 60) else {
                    summary.invalidTimestamp += 1
                    continue
                }
                switch value(row["hrvValue"]) {
                case .zero: summary.zero += 1
                case .invalid255: summary.invalid255 += 1
                case .outOfRange: summary.outOfRange += 1
                case .unreadable: summary.unreadable += 1
                case .valid(let value):
                    if byMinute[time.date] != nil {
                        summary.duplicates += 1
                    } else {
                        byMinute[time.date] = Record(date: time.date, value: value, hour: time.hour)
                    }
                }
            }
            day.valid = byMinute.count
            summary.days.append(day)
            summary.records += byMinute.values
        }
        summary.otherKeys = other.count
        summary.records.sort { $0.date < $1.date }
        return summary
    }

    /// Only whether the minute has RR intervals. The intervals themselves are not kept.
    static func hasRR(_ raw: Any?) -> Bool {
        guard let list = raw as? [Any] else { return false }
        return list.contains { (number($0) ?? 0) > 0 }
    }

    // MARK: - Stress

    static func summarizeStress(_ input: [[[String: Any]]]) -> StressSummary {
        var summary = StressSummary()
        for blocks in input {
            var rows = 0
            for block in blocks {
                summary.blocksRead += 1
                guard let raw = block["stress"], !(raw is NSNull) else { continue }
                rows += 1
                guard let value = number(raw) else {
                    summary.unreadable += 1
                    continue
                }
                if value != 0 { summary.nonZero += 1 }
                if value < 0 || value > 100 { summary.outOfRange += 1 }
            }
            summary.rowsByDay.append(rows)
        }
        return summary
    }

    // MARK: - Capabilities

    /// `VPPeripheralModel`: a non-zero `hrvType` means HRV.
    static func hrvSupported(_ hrvType: Int?) -> Bool? { hrvType.map { $0 != 0 } }

    /// `stressType` 0 and 1 are unsupported, and the SDK stores stress only from 2.
    static func stressSupported(_ stressType: Int?) -> Bool? { stressType.map { $0 > 1 } }

    /// Window the SDK aggregator applies to stored records of this `hrvType`.
    static func hrvWindow(_ hrvType: Int?) -> String {
        guard let hrvType else { return "unknown" }
        switch hrvType {
        case 0: return "none"
        case 3, 4, 6: return "00:00-24:00"
        default: return "00:00-08:00"
        }
    }

    static func stressReason(stressType: Int?, summary: StressSummary?) -> String {
        guard let summary else { return "database_not_read" }
        if summary.nonZero > 0 { return "records_found" }
        if summary.rows > 0 { return "only_zero_or_unreadable" }
        if summary.blocksRead == 0 { return "no_daily_blocks" }
        guard let supported = stressSupported(stressType) else { return "key_absent_capability_unknown" }
        return supported ? "key_absent" : "stress_type_unsupported"
    }

    /// Byte 7 of `deviceFuctionData` is the fatigue flag the SDK checks before a fatigue test.
    static func fatigueFlag(_ packet: Data?) -> Int? {
        guard let packet, packet.count > 7 else { return nil }
        return Int(packet[packet.startIndex + 7])
    }
}

/// Everything the HRV and stress diagnostics read in one pass.
struct HRVDiagnosticsSnapshot: Equatable {
    struct Capabilities: Equatable {
        var hrvType: Int?
        var stressType: Int?
        var hrvSupportAllDayRaw: Bool?
        var healthGlanceType: Int?
        var ecgType: Int?
        var metType: Int?
        var gsrType: Int?
        var funcAssessmentType: Int?
        var fatigueFlag: Int?
        var fiveProtocolType: Int?
        var saveDays: Int?
        var hrvSwitch = WatchMonitoringLogic.SwitchState.unknown
        var stressSwitch = WatchMonitoringLogic.SwitchState.unknown
        var ppgSwitch = WatchMonitoringLogic.SwitchState.unknown
        var hrSwitch = WatchMonitoringLogic.SwitchState.unknown
    }

    enum Source: String {
        case connected
        case paired
        case noDevice = "no_device"
        case sdkNotReady = "sdk_not_ready"
        case readFailed = "read_failed"
    }

    var source: Source
    var capabilities = Capabilities()
    var hrv: HRVDiagnosticsLogic.Summary?
    var stress: HRVDiagnosticsLogic.StressSummary?
    var readAt: Date

    /// Lines for the shared Bluetooth report. Counts and flags only, never measured values.
    func reportLines(calendar: Calendar = HRVDiagnosticsLogic.calendar()) -> [String] {
        func text<T>(_ value: T?) -> String { value.map { "\($0)" } ?? "unknown" }
        func list(_ values: [Int]) -> String { values.isEmpty ? "none" : values.map(String.init).joined(separator: "/") }
        let c = capabilities
        var lines = ["hrvStress:"]
        lines.append("source=\(source.rawValue) fiveProtocolType=\(text(c.fiveProtocolType)) saveDays=\(text(c.saveDays))")
        lines.append(
            "hrvType=\(text(c.hrvType)) stressType=\(text(c.stressType)) hrvSupportAllDayRaw=\(c.hrvSupportAllDayRaw.map { $0 ? "YES" : "NO" } ?? "unknown") hrvWindowFromType=\(HRVDiagnosticsLogic.hrvWindow(c.hrvType)) healthGlanceType=\(text(c.healthGlanceType))"
        )
        lines.append(
            "ecgType=\(text(c.ecgType)) metType=\(text(c.metType)) gsrType=\(text(c.gsrType)) funcAssessmentType=\(text(c.funcAssessmentType)) fatigueFlag=\(text(c.fatigueFlag))"
        )
        lines.append(
            "hrvSwitch(13)=\(c.hrvSwitch.rawValue) stressSwitch(29)=\(c.stressSwitch.rawValue) ppgSwitch(17)=\(c.ppgSwitch.rawValue) hrSwitch(5)=\(c.hrSwitch.rawValue)"
        )

        lines.append("hrv:")
        if let hrv {
            let keys = hrv.keys.sorted() + (hrv.otherKeys > 0 ? ["other:\(hrv.otherKeys)"] : [])
            lines.append(
                "rowsByDay=\(list(hrv.days.map(\.rows))) validByDay=\(list(hrv.days.map(\.valid))) zero=\(hrv.zero) invalid255=\(hrv.invalid255) outOfRange=\(hrv.outOfRange) unreadable=\(hrv.unreadable) duplicateCount=\(hrv.duplicates) invalidTimestamp=\(hrv.invalidTimestamp)"
            )
            lines.append(
                "firstTime=\(hrv.first.map { HRVDiagnosticsLogic.stamp($0.date, calendar: calendar) } ?? "none") lastTime=\(hrv.last.map { HRVDiagnosticsLogic.stamp($0.date, calendar: calendar) } ?? "none") hoursWithData=\(list(hrv.hours)) usualIntervalMin=\(text(hrv.usualInterval))"
            )
            lines.append(
                "daytimeRecords=\(hrv.dayCount) nighttimeRecords=\(hrv.nightCount) nightWindow=00:00-08:00 rowsWithRR=\(hrv.rowsWithRR)"
            )
            lines.append(
                "protocolType=\(hrv.protocolTypes.isEmpty ? "unknown" : list(hrv.protocolTypes.sorted())) testTypeCounts=\(WatchHistoryLogic.summary(hrv.testTypes)) keys=\(keys.isEmpty ? "none" : keys.joined(separator: "/"))"
            )
        } else {
            lines.append("rowsByDay=unknown validByDay=unknown zero=unknown invalid255=unknown outOfRange=unknown duplicateCount=unknown invalidTimestamp=unknown")
            lines.append("firstTime=unknown lastTime=unknown hoursWithData=unknown usualIntervalMin=unknown daytimeRecords=unknown nighttimeRecords=unknown")
            lines.append("protocolType=unknown testTypeCounts=unknown keys=unknown")
        }

        lines.append("stress:")
        let supported = HRVDiagnosticsLogic.stressSupported(c.stressType).map { $0 ? "yes" : "no" } ?? "unknown"
        let reason = HRVDiagnosticsLogic.stressReason(stressType: c.stressType, summary: stress)
        if let stress {
            lines.append(
                "keyPresent=\(stress.blocksRead == 0 ? "unknown" : (stress.rows > 0 ? "yes" : "no")) rowsByDay=\(list(stress.rowsByDay)) nonZero=\(stress.nonZero) unreadable=\(stress.unreadable) outOfRange=\(stress.outOfRange) supported=\(supported) reason=\(reason)"
            )
        } else {
            lines.append("keyPresent=unknown rowsByDay=unknown nonZero=unknown supported=\(supported) reason=\(reason)")
        }
        return lines
    }
}
