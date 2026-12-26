#if DEBUG || TAMYRFLOW_BETA
import Foundation

/// One long watch transfer at a time. AllData, sleep sync and the manual-store check share the same
/// SDK buffers and callback blocks, so overlapping them mixes packets of different commands.
@MainActor
enum WatchBleGate {
    enum Owner: String {
        case fullSync = "full_sync"
        case sleepSync = "sleep_sync"
        case manualStoreCheck = "manual_store_check"
    }

    private(set) static var owner: Owner?
    private static var blockedUntil = Date.distantPast

    /// Step polling and live tests wait for the current transfer.
    static var isBusy: Bool { owner != nil }

    static func acquire(_ candidate: Owner) -> Bool {
        guard owner == nil, Date() >= blockedUntil else { return false }
        owner = candidate
        return true
    }

    /// For a user request that must not fail only because an automatic sync is finishing.
    static func acquire(_ candidate: Owner, waitingUpTo limit: TimeInterval) async -> Bool {
        let deadline = Date().addingTimeInterval(limit)
        while !acquire(candidate) {
            guard Date() < deadline, !Task.isCancelled else { return false }
            try? await Task.sleep(nanoseconds: 300_000_000)
        }
        return true
    }

    static func waitUntilFree(limit: TimeInterval) async {
        let deadline = Date().addingTimeInterval(limit)
        while isBusy, Date() < deadline {
            try? await Task.sleep(nanoseconds: 200_000_000)
        }
    }

    /// After a timeout the watch may still be sending. `cooldown` keeps the next command away from those packets.
    static func release(_ candidate: Owner, cooldown: TimeInterval = 0) {
        guard owner == candidate else { return }
        owner = nil
        blockedUntil = Date().addingTimeInterval(cooldown)
    }
}
#endif
