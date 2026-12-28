#if TAMYRFLOW_BETA
import SwiftUI

struct SleepMetricPageView: View {
    @ObservedObject private var sync = BetaSleepSyncService.shared
    @ObservedObject private var history = SleepHistoryStore.shared
    @ObservedObject private var watchSync = WatchFullSyncService.shared
    @EnvironmentObject private var language: LanguageStore
    @Environment(\.appRouter) private var router
    @Environment(\.dismiss) private var dismiss
    /// Belongs to this screen only, so the home and indicators cards keep showing the latest sleep.
    @State private var date = SleepPresentation.day(BetaSleepSyncService.shared.homeSleep?.date ?? Date())

    var body: some View {
        let _ = language.revision
        SleepScreenView(
            date: date,
            sessions: history.sessions(on: date),
            lastSyncedAt: history.lastSyncedAt,
            isSyncing: history.isRefreshing || sync.isSyncing || watchSync.isRunning,
            syncFailed: history.refreshFailed,
            onBack: {
                if let router { router.pop() } else { dismiss() }
            },
            onSelectDate: { newDate in
                date = newDate
                router?.sleepDate = newDate
                history.load(newDate)
            },
            onRefresh: {
                // Not tied to the screen: leaving it must not cancel the read.
                let shown = date
                Task {
                    await history.refresh()
                    history.load(shown)
                }
            }
        )
        .onAppear {
            history.refreshFailed = false
            if let remembered = router?.sleepDate { date = remembered }
            history.load(date)
        }
        .onChange(of: history.lastSyncedAt) { _, _ in history.load(date) }
        .onChange(of: sync.isSyncing) { _, syncing in
            // A timed out sync may still have stored records.
            if !syncing { history.load(date) }
        }
    }
}
#endif
