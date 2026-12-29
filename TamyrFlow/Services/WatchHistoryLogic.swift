import Foundation

/// Decodes the reply of `readManualTestDataWithTimestamp:dataType:result:`.
///
/// VeepooBleSDK 2.2.69.15 sends the type mask to the watch unchanged but parses only group 0
/// (blood pressure). The layout of the other groups was taken from the official 2.2.121.15 parser:
///
///     A1 <len> <type> <bodyLength u32>  then `bodyLength` bytes of records
///     B0 <recordLength u32>             then `recordLength` bytes of fields
///     C0 <len> <timestamp u32>          C2 <len> <payload>
enum ManualStoreParser {
    /// Bit index in the request mask and group type in the reply.
    enum Kind: UInt8, CaseIterable {
        case bloodPressure = 0
        case heartRate = 1
        case bloodOxygen = 4
        case temperature = 5

        var requestMask: UInt { 1 << UInt(rawValue) }
    }

    struct Record: Equatable {
        var kind: Kind
        var timestamp: UInt32
        var value: Double
        var secondary: Double?
    }

    struct Reply: Equatable {
        var records: [Record] = []
        /// Group types present in the reply, including types this app does not use.
        var groupTypes: [UInt8] = []
        var rejected: [String: Int] = [:]
    }

    static func parse(_ data: Data) -> Reply {
        let bytes = [UInt8](data)
        var reply = Reply()
        var offset = 0
        while offset < bytes.count {
            guard bytes[offset] == 0xA1, offset + 7 <= bytes.count else {
                reply.rejected["bad_group_header", default: 0] += 1
                break
            }
            let headerEnd = offset + 2 + Int(bytes[offset + 1])
            let type = bytes[offset + 2]
            guard let bodyLength = uint32(bytes, at: offset + 3),
                  headerEnd <= bytes.count,
                  Int(bodyLength) <= bytes.count - headerEnd else {
                reply.rejected["truncated_group", default: 0] += 1
                break
            }
            reply.groupTypes.append(type)
            let bodyEnd = headerEnd + Int(bodyLength)
            if let kind = Kind(rawValue: type) {
                parseRecords(Array(bytes[headerEnd..<bodyEnd]), kind: kind, into: &reply)
            }
            offset = max(bodyEnd, offset + 1)
        }
        return reply
    }

    private static func parseRecords(_ bytes: [UInt8], kind: Kind, into reply: inout Reply) {
        var offset = 0
        while offset < bytes.count {
            guard bytes[offset] == 0xB0, let length = uint32(bytes, at: offset + 1),
                  Int(length) <= bytes.count - offset - 5 else {
                reply.rejected["bad_record_header", default: 0] += 1
                return
            }
            let end = offset + 5 + Int(length)
            switch parseRecord(Array(bytes[(offset + 5)..<end]), kind: kind) {
            case .success(let record): reply.records.append(record)
            case .failure(let reason): reply.rejected[reason.rawValue, default: 0] += 1
            }
            offset = end
        }
    }

    private enum Rejection: String, Error {
        case missingTimestamp = "missing_timestamp"
        case missingPayload = "missing_payload"
        case outOfRange = "out_of_range"
    }

    private static func parseRecord(_ bytes: [UInt8], kind: Kind) -> Result<Record, Rejection> {
        var timestamp: UInt32 = 0
        var payload: [UInt8] = []
        var offset = 0
        while offset + 2 <= bytes.count {
            // C4 carries a 32-bit length, the other fields an 8-bit one.
            let field = bytes[offset]
            let start: Int
            let length: Int
            if field == 0xC4 {
                guard let long = uint32(bytes, at: offset + 1) else { break }
                start = offset + 5
                length = Int(long)
            } else {
                start = offset + 2
                length = Int(bytes[offset + 1])
            }
            guard length <= bytes.count - start else { break }
            if field == 0xC0, let value = uint32(bytes, at: start) { timestamp = value }
            if field == 0xC2 { payload = Array(bytes[start..<(start + length)]) }
            offset = start + length
        }
        guard timestamp > 0 else { return .failure(.missingTimestamp) }

        func word(_ index: Int) -> Double? {
            guard index + 2 <= payload.count else { return nil }
            return Double(UInt16(payload[index]) | UInt16(payload[index + 1]) << 8)
        }

        switch kind {
        case .heartRate, .bloodOxygen:
            guard !payload.isEmpty else { return .failure(.missingPayload) }
            let range = kind == .heartRate ? MetricRange.heartRate : MetricRange.oxygen
            // The payload is an array of readings. The last valid one is the end of the measurement.
            guard let value = payload.map(Double.init).last(where: range.contains) else {
                return .failure(.outOfRange)
            }
            return .success(Record(kind: kind, timestamp: timestamp, value: value, secondary: nil))
        case .temperature:
            // Skin temperature first, body temperature second, both in tenths of a degree.
            guard let raw = word(2) else { return .failure(.missingPayload) }
            let value = raw / 10
            guard MetricRange.temperature.contains(value) else { return .failure(.outOfRange) }
            return .success(Record(kind: kind, timestamp: timestamp, value: value, secondary: nil))
        case .bloodPressure:
            guard let systolic = word(2), let diastolic = word(4) else { return .failure(.missingPayload) }
            guard MetricRange.systolic.contains(systolic), MetricRange.diastolic.contains(diastolic) else {
                return .failure(.outOfRange)
            }
            return .success(Record(kind: kind, timestamp: timestamp, value: systolic, secondary: diastolic))
        }
    }

    private static func uint32(_ bytes: [UInt8], at index: Int) -> UInt32? {
        guard index >= 0, index + 4 <= bytes.count else { return nil }
        return (0..<4).reduce(UInt32(0)) { $0 | UInt32(bytes[index + $1]) << UInt32(8 * $1) }
    }
}

enum MetricRange {
    static let heartRate = 30.0...250.0
    static let oxygen = 70.0...100.0
    static let temperature = 30.0...45.0
    static let systolic = 60.0...250.0
    static let diastolic = 30.0...180.0
}

enum WatchHistoryLogic {
    /// Heart readings of one stored block as (minute offset, bpm).
    /// This watch protocol stores no `heartValue`, only per-minute `ecgs` and `ppgs` arrays.
    /// The SDK itself takes `ecgs` first and falls back to `ppgs` for the same minute.
    static func heartReadings(heartValue: Double?, ecgs: [Double], ppgs: [Double]) -> [(minute: Int, bpm: Double)] {
        if let heartValue, MetricRange.heartRate.contains(heartValue) {
            return [(0, heartValue)]
        }
        return (0..<max(ecgs.count, ppgs.count)).compactMap { index in
            let candidates = [ecgs, ppgs].compactMap { $0.indices.contains(index) ? $0[index] : nil }
            guard let bpm = candidates.first(where: MetricRange.heartRate.contains) else { return nil }
            return (index, bpm)
        }
    }

    /// What the watch sent in the pulse fields of one five-minute block.
    enum PulseBlock: String {
        case hasPulse = "pulse"
        /// The block has no pulse arrays at all.
        case fieldMissing = "field_missing"
        /// The arrays are there and hold only zeros: the watch did not measure in these minutes.
        case allZero = "all_zero"
        case outOfRange = "out_of_range"
    }

    static func pulseBlock(heartValue: Double?, ecgs: [Double], ppgs: [Double]) -> PulseBlock {
        if !heartReadings(heartValue: heartValue, ecgs: ecgs, ppgs: ppgs).isEmpty { return .hasPulse }
        let values = [heartValue].compactMap { $0 } + ecgs + ppgs
        if values.isEmpty { return .fieldMissing }
        return values.allSatisfy { $0 == 0 } ? .allZero : .outOfRange
    }

    /// Blocks without pulse in which the watch did save another reading. It was on the wrist then,
    /// so the missing pulse is not explained by the watch being taken off.
    static func blocksWithOtherReadings(_ blockStarts: [Date], readings: [Date], length: TimeInterval = 300) -> Int {
        let slots = Set(readings.map { Int(($0.timeIntervalSince1970 / length).rounded(.down)) })
        return blockStarts.filter { slots.contains(Int(($0.timeIntervalSince1970 / length).rounded(.down))) }.count
    }

    /// Usual distance between neighbouring records in minutes. Nil when there are too few to tell.
    static func usualInterval(_ dates: [Date]) -> Int? {
        let sorted = dates.sorted()
        let gaps = zip(sorted.dropFirst(), sorted).map { Int(($0.timeIntervalSince($1) / 60).rounded()) }.filter { $0 > 0 }.sorted()
        return gaps.count >= 5 ? gaps[gaps.count / 2] : nil
    }

    enum Outcome: String {
        case complete = "Complete"
        case partial = "Partial"
        case timeout = "Timeout"
        case failed = "Failed"
    }

    /// Joins the AllData result with what is stored after it. Cloud upload and the manual-store
    /// experiment are reported separately and do not change this status.
    static func overall(allData: Outcome?, metricsWithRecords: Int, metricCount: Int) -> Outcome {
        if allData == .complete, metricsWithRecords == metricCount { return .complete }
        if allData == .complete || metricsWithRecords > 0 { return .partial }
        return allData ?? .failed
    }

    /// Records that have no stored counterpart. Two records of one metric closer than `tolerance` are the same reading.
    static func missing(_ dates: [Date], stored: [Date], tolerance: TimeInterval = 30) -> [Date] {
        var taken = stored
        return dates.sorted().filter { date in
            if taken.contains(where: { abs($0.timeIntervalSince(date)) <= tolerance }) { return false }
            taken.append(date)
            return true
        }
    }

    static func summary(_ counts: [String: Int]) -> String {
        counts.isEmpty ? "none" : counts.sorted { $0.key < $1.key }.map { "\($0.key):\($0.value)" }.joined(separator: ",")
    }
}

enum WatchSyncTrigger: String, CaseIterable {
    case connected
    case launch
    case foreground
    case pull
    case periodic
    case manualCheck
}

/// Decides when AllData may start. Joining a running sync is handled by the service.
enum WatchSyncPolicy {
    /// AllData once crashed inside the SDK. After this many unfinished runs in a row the automatic sync turns itself off.
    static let interruptionLimit = 2

    static func minimumInterval(for trigger: WatchSyncTrigger) -> TimeInterval {
        switch trigger {
        case .manualCheck: return 0
        case .pull: return 15
        case .connected, .launch, .foreground: return 2 * 60
        case .periodic: return 10 * 60
        }
    }

    static func retryDelay(failures: Int) -> TimeInterval {
        switch failures {
        case ...0: return 0
        case 1: return 60
        case 2: return 5 * 60
        default: return 30 * 60
        }
    }

    static func shouldStart(_ trigger: WatchSyncTrigger, now: Date, lastStart: Date?, lastFinish: Date?, failures: Int) -> Bool {
        let sinceStart = lastStart.map { now.timeIntervalSince($0) } ?? .infinity
        switch trigger {
        case .manualCheck:
            return true
        case .pull:
            return sinceStart >= minimumInterval(for: trigger)
        case .connected, .launch, .foreground, .periodic:
            if failures > 0 { return sinceStart >= retryDelay(failures: failures) }
            let sinceFinish = lastFinish.map { now.timeIntervalSince($0) } ?? .infinity
            // A clock moved back must not block the sync forever.
            return sinceFinish < 0 || sinceFinish >= minimumInterval(for: trigger)
        }
    }
}

/// Automatic monitoring settings as the watch reports them.
enum WatchMonitoringLogic {
    enum SwitchState: String {
        case unsupported
        case enabled
        case disabled
        /// The watch has not sent this setting, or sent a value the SDK does not describe.
        case unknown
        /// The watch did not answer the request.
        case timeout
    }

    /// Bytes of the switch packets: 0 means no such function, 1 on, 2 off.
    static func state(packet: Data?, index: Int) -> SwitchState {
        guard let packet, index >= 0, index < packet.count else { return .unknown }
        switch packet[packet.startIndex + index] {
        case 0: return .unsupported
        case 1: return .enabled
        case 2: return .disabled
        default: return .unknown
        }
    }

    /// Position of a `VPSettingBaseFunctionSwitchType` value in its packet, as the SDK computes it.
    static func position(ofSwitch type: Int) -> (secondPacket: Bool, index: Int) {
        type > 20 ? (true, type - 20) : (false, type - 1)
    }

    /// The SDK gives only the smallest step. Offers its multiples up to two hours and the current value.
    static func intervals(step: Int, current: Int) -> [Int] {
        guard step > 0 else { return [] }
        let offered = [1, 2, 3, 4, 6, 12].map { $0 * step }.filter { $0 <= 120 }
        return Array(Set(offered + (current > 0 ? [current] : []))).sorted()
    }
}
