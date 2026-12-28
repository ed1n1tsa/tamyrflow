#if TAMYRFLOW_BETA
import Foundation

/// The wire format contains only integer SDK measurements, absolute times and local offsets.
/// `day` is UTC. No identifier, RR data or client-computed aggregates in a day payload.
struct HRVCloudDay: Codable, Equatable, Sendable {
    let day: String
    var seconds_utc: [Int] = []
    var values_ms: [Int] = []
    var offsets_min: [Int] = []

    enum Invalid: Error { case series, acknowledgement, localWrite }

    private static func utcCalendar() -> Calendar {
        HRVDiagnosticsLogic.calendar(timeZone: TimeZone(secondsFromGMT: 0)!)
    }

    /// Derive the original offset even for Beta 21 files. Never apply the current
    /// phone time zone to a saved watch reading.
    static func pending(_ samples: [HRVSample], excluding known: Set<Date>) -> [HRVCloudDay] {
        let utc = utcCalendar()
        var days: [Int: HRVCloudDay] = [:]
        for sample in samples where !known.contains(sample.recordedAt) {
            guard let value = Int(exactly: sample.value), HRVDiagnosticsLogic.validRange.contains(sample.value),
                  let instant = Int(exactly: sample.recordedAt.timeIntervalSince1970), instant > 0,
                  let hour = Int(sample.clock.dropFirst(11).prefix(2)), let minute = Int(sample.clock.suffix(2)),
                  (0...23).contains(hour), (0...59).contains(minute) else { continue }
            let second = instant % 86400
            let midnight = instant - second
            let base = Date(timeIntervalSince1970: Double(midnight))
            let key = String(sample.clock.prefix(10))
            let day = days[midnight]?.day ?? HRVDiagnosticsLogic.dayKey(base, calendar: utc)
            let shift = key == day ? 0 : (key < day ? -1 : 1)
            let offset = shift * 1440 + hour * 60 + minute - second / 60
            guard (-840...840).contains(offset) else { continue }
            if days[midnight] == nil { days[midnight] = HRVCloudDay(day: day) }
            days[midnight]?.seconds_utc.append(second)
            days[midnight]?.values_ms.append(value)
            days[midnight]?.offsets_min.append(offset)
        }
        return days.values.sorted { $0.day > $1.day }
    }

    func measurements() throws -> [HRVSample] {
        let utc = Self.utcCalendar()
        let parts = day.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3, (2000...9999).contains(parts[0]),
              let base = utc.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2])),
              HRVDiagnosticsLogic.dayKey(base, calendar: utc) == day,
              !seconds_utc.isEmpty, seconds_utc.count == values_ms.count,
              offsets_min.count == values_ms.count else { throw Invalid.series }
        let previous = HRVDiagnosticsLogic.dayKey(base.addingTimeInterval(-86400), calendar: utc)
        let next = HRVDiagnosticsLogic.dayKey(base.addingTimeInterval(86400), calendar: utc)
        return try seconds_utc.indices.map { i in
            let second = seconds_utc[i]
            let offset = offsets_min[i]
            let value = Double(values_ms[i])
            guard (0..<86400).contains(second), (-840...840).contains(offset),
                  HRVDiagnosticsLogic.validRange.contains(value) else { throw Invalid.series }
            let local = second / 60 + offset
            let localDay = local < 0 ? previous : (local >= 1440 ? next : day)
            let minute = (local + 1440) % 1440
            let clock = localDay + String(format: "T%02d:%02d", minute / 60, minute % 60)
            return HRVSample(recordedAt: base.addingTimeInterval(Double(second)), value: value, clock: clock)
        }
    }
}

struct HRVCloudScope: Equatable, Sendable {
    let account: String
    let deviceKey: String
}

@MainActor
protocol HRVCloudTransport {
    func fetch(_ scope: HRVCloudScope) async throws -> [HRVCloudDay]
    func merge(_ days: [HRVCloudDay], for scope: HRVCloudScope) async throws -> [HRVCloudDay]
}

/// One session per active account/watch. The protected local history is the durable
/// outbox. Rebuilding the acknowledgement set from the server also covers a lost
/// response, a restart offline and the initial upload of a Beta 21 history.
@MainActor
final class HRVCloudSync {
    let scope: HRVCloudScope
    private var confirmed = Set<Date>()
    private var restored: Date?
    private var running = false
    private var changed = false

    init(scope: HRVCloudScope) { self.scope = scope }

    func sync(using transport: HRVCloudTransport, current: () -> [HRVSample]?,
              accept: ([HRVSample]) throws -> Void) async throws {
        guard !running else { changed = true; return }
        running = true
        defer { running = false }
        guard current() != nil else { return }
        if restored.map({ Date().timeIntervalSince($0) >= 1800 }) ?? true {
            let rows = try await transport.fetch(scope)
            guard current() != nil else { return }
            let remote = try rows.flatMap { try $0.measurements() }
            try accept(remote)
            confirmed = Set(remote.map(\.recordedAt))
            restored = Date()
        }
        repeat {
            changed = false
            guard let local = current() else { return }
            let pending = HRVCloudDay.pending(local, excluding: confirmed)
            for start in stride(from: 0, to: pending.count, by: 32) {
                let batch = Array(pending[start...].prefix(32))
                let response = try await transport.merge(batch, for: scope)
                guard current() != nil else { return }
                let merged = try response.flatMap { try $0.measurements() }
                let accepted = Set(merged.map(\.recordedAt))
                for day in batch {
                    guard try day.measurements().allSatisfy({ accepted.contains($0.recordedAt) }) else {
                        throw HRVCloudDay.Invalid.acknowledgement
                    }
                }
                try accept(merged)
                confirmed.formUnion(accepted)
            }
        } while changed
    }
}
#endif
