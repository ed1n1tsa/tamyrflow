#if TAMYRFLOW_BETA
import Combine
import Foundation

/// Saved sleep days for the sleep screen. Reads only what the SDK already stored and starts no transfer.
/// A day that was shown once stays on the phone, so a lost connection or a failed sync does not empty the screen.
@MainActor
final class SleepHistoryStore: ObservableObject {
    static let shared = SleepHistoryStore()

    @Published private(set) var days: [String: [SleepSession]] = [:]
    @Published private(set) var lastSyncedAt: Date?
    @Published private(set) var isRefreshing = false
    @Published var refreshFailed = false

    private static let daysKey = "sleepDays"
    private static let syncedKey = "sleepSyncedAt"
    private static let keptDays = 30

    private var cache: MetricHistorySyncService { .shared }
    private var sleep: BetaSleepSyncService { .shared }

    private init() {}

    func sessions(on date: Date) -> [SleepSession] {
        days[Self.key(date)] ?? []
    }

    func load(_ date: Date) {
        var stored: [String: [SleepSession]] = cache.load(Self.daysKey) ?? [:]
        if let segments = sleep.storedSegments(on: date) {
            Self.put(segments, on: date, into: &stored)
            if stored != days { cache.save(stored, as: Self.daysKey) }
        }
        if stored != days { days = stored }
        let synced: Date? = cache.load(Self.syncedKey) ?? WatchFullSyncService.shared.lastCompleteAt
        if synced != lastSyncedAt { lastSyncedAt = synced }
    }

    /// Called after AllData has finished, so every day the watch keeps is stored for offline use.
    func recordSuccessfulSync() {
        let now = Date()
        lastSyncedAt = now
        refreshFailed = false
        cache.save(now, as: Self.syncedKey)
        var stored: [String: [SleepSession]] = cache.load(Self.daysKey) ?? [:]
        for date in Set(sleep.availableDates + [Calendar.current.startOfDay(for: sleep.selectedDate)]) {
            if let segments = sleep.storedSegments(on: date) { Self.put(segments, on: date, into: &stored) }
        }
        days = stored
        cache.save(stored, as: Self.daysKey)
    }

    /// The user's refresh. Joins a running sync instead of starting a second AllData.
    func refresh() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        refreshFailed = false
        defer { isRefreshing = false }
        let before = lastSyncedAt
        let full = WatchFullSyncService.shared
        if full.isRunning {
            await full.sync(.pull)
        } else {
            await sleep.synchronize()
        }
        load(sleep.selectedDate)
        refreshFailed = lastSyncedAt == before
    }

    private static func put(_ segments: [BetaSleepSyncService.Segment], on date: Date, into days: inout [String: [SleepSession]]) {
        let sessions = SleepPresentation.ordered(segments.map(session))
        // An empty read keeps the saved day: the SDK database may be cleared or half written.
        guard !sessions.isEmpty else { return }
        days[key(date)] = sessions
        for old in days.keys.sorted().dropLast(keptDays) { days[old] = nil }
    }

    private static func session(_ segment: BetaSleepSyncService.Segment) -> SleepSession {
        let time = SleepPresentation.interval(
            start: BetaSleepSyncService.parseSleepDate(segment.fallAsleep),
            end: BetaSleepSyncService.parseSleepDate(segment.wake)
        )
        let spans = time.start.map {
            SleepPresentation.spans(stages: segment.phases.map(\.stage), start: $0, pointSeconds: segment.pointSeconds ?? 60)
        } ?? []
        return SleepSession(
            id: segment.id,
            start: time.start,
            end: time.end,
            totalMinutes: segment.totalMinutes,
            deepMinutes: segment.deepMinutes,
            lightMinutes: segment.lightMinutes,
            remMinutes: segment.remMinutes,
            awakeMinutes: segment.awakeMinutes,
            awakenings: segment.awakeCount,
            spans: spans
        )
    }

    private static func key(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
}
#endif
