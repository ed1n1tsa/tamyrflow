#if TAMYRFLOW_BETA
import SwiftUI

struct SleepMetricPageView: View {
    @ObservedObject private var sync = BetaSleepSyncService.shared
    @ObservedObject private var history = SleepHistoryStore.shared
    @ObservedObject private var watchSync = WatchFullSyncService.shared
    @EnvironmentObject private var language: LanguageStore
    @Environment(\.dismiss) private var dismiss

    private var date: Date { SleepPresentation.day(sync.selectedDate) }

    var body: some View {
        SleepScreenView(
            date: date,
            sessions: history.sessions(on: date),
            lastSyncedAt: history.lastSyncedAt,
            isSyncing: history.isRefreshing || sync.isSyncing || watchSync.isRunning,
            syncFailed: history.refreshFailed,
            onBack: { dismiss() },
            onSelectDate: { newDate in
                sync.selectedDate = newDate
                history.load(newDate)
            },
            onRefresh: {
                // Not tied to the screen: leaving it must not cancel the read.
                Task { await history.refresh() }
            }
        )
        .id(language.code)
        .onAppear {
            history.refreshFailed = false
            sync.loadSelectedDateFromDatabase()
            history.load(date)
        }
        .onChange(of: sync.selectedDate) { _, _ in
            sync.loadSelectedDateFromDatabase()
            history.load(date)
        }
        .onChange(of: sync.snapshot) { _, _ in history.load(date) }
    }
}
#endif
