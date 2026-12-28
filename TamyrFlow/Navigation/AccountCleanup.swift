#if TAMYRFLOW_BETA
import SwiftUI

/// Removes what the previous account left on screen and in notifications.
@MainActor
enum AccountCleanup {
    static func clearUserState() {
        AppNotificationsStore.shared.clearAll()
        MetricHistorySyncService.shared.loadCache()
        BetaSleepSyncService.shared.loadLatestStoredSleepForHome()
        SleepHistoryStore.shared.load(Date())
        HRVHistoryStore.shared.reload()
        Task { await GoalNotificationService.cancelAllGoalNotifications() }
    }
}

struct ProfileLoadErrorView: View {
    @EnvironmentObject private var auth: AuthService
    @EnvironmentObject private var language: LanguageStore

    var body: some View {
        let _ = language.revision
        VStack(spacing: 16) {
            Spacer()
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(ProfileTheme.accentSoft)
                .accessibilityHidden(true)
            Text(L10n.Nav.profileErrorTitle)
                .font(AppFont.interBold(20))
                .foregroundStyle(.white)
            Text(L10n.Nav.profileErrorBody)
                .font(AppFont.interBold(14))
                .foregroundStyle(ProfileTheme.muted)
            Button {
                Task { await auth.retryProfile() }
            } label: {
                Text(L10n.Nav.retry)
                    .font(AppFont.interBold(15))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity, minHeight: 50)
                    .background(Capsule().fill(ProfileTheme.accent))
            }
            .buttonStyle(.plain)
            .padding(.top, 8)
            Button(L10n.Profile.logout) {
                Task { await auth.signOut() }
            }
            .font(AppFont.interBold(14))
            .foregroundStyle(ProfileTheme.muted)
            .frame(minHeight: 44)
            Spacer()
        }
        .multilineTextAlignment(.center)
        .padding(28)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background { ProfileSetupBackground() }
        .preferredColorScheme(.dark)
    }
}
#endif
