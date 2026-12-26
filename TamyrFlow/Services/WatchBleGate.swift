#if DEBUG || TAMYRFLOW_BETA
import Foundation

/// One long watch transfer at a time. AllData, sleep sync and saved-metric reads share the same
/// SDK buffers and callback blocks, so overlapping them mixes packets of different commands.
@MainActor
enum WatchBleGate {
    enum Owner: String {
        case fullSync = "full_sync"
        case sleepSync = "sleep_sync"
        case metricSync = "metric_sync"
    }

    private(set) static var owner: Owner?
    private static var blockedUntil = Date.distantPast

    /// AllData streams for a long time, so step polling and live tests wait for it.
    static var isAllDataRunning: Bool { owner == .fullSync || owner == .sleepSync }

    static func acquire(_ candidate: Owner) -> Bool {
        guard owner == nil, Date() >= blockedUntil else { return false }
        owner = candidate
        return true
    }

    /// After a timeout the watch may still be sending. `cooldown` keeps the next command away from those packets.
    static func release(_ candidate: Owner, cooldown: TimeInterval = 0) {
        guard owner == candidate else { return }
        owner = nil
        blockedUntil = Date().addingTimeInterval(cooldown)
    }
}
#endif
