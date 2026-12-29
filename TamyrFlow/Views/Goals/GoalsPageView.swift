import SwiftUI

/// Root of the Goals tab: empty state ↔ list, plus create/edit wizard.
struct GoalsPageView: View {
    @EnvironmentObject private var language: LanguageStore
    @StateObject private var service: GoalsService
    @State private var showCreate = false
    @State private var editingGoal: Goal?
    @State private var showHistory = false
    @State private var errorAlert: String?

    init(auth: AuthService) {
        _service = StateObject(wrappedValue: GoalsService(auth: auth))
    }

    #if TAMYRFLOW_BETA
    @Environment(\.appRouter) private var router
    @ObservedObject private var watchSync = WatchFullSyncService.shared

    init(service: GoalsService) {
        _service = StateObject(wrappedValue: service)
    }

    var body: some View {
        let _ = language.revision
        ZStack {
            GoalsBackgroundView()

            VStack(spacing: 0) {
                if let error = service.lastError {
                    InlineErrorBanner(message: error, retry: { Task { await service.refresh() } }, close: { service.lastError = nil })
                        .padding(.horizontal, ProfileTheme.contentInset)
                        .padding(.top, 8)
                }
                Group {
                    if service.isLoading && service.goals.isEmpty {
                        ProgressView()
                            .tint(.white)
                            .frame(maxHeight: .infinity)
                    } else if service.goals.isEmpty {
                        VStack(spacing: 0) {
                            GoalsEmptyStateView {
                                showCreate = true
                            }
                            Button { router?.push(.goalsHistory) } label: {
                                Label(L10n.Goals.historyTitle, systemImage: "clock.arrow.circlepath")
                                    .font(AppFont.interBold(14))
                                    .foregroundStyle(ProfileTheme.accentSoft)
                                    .frame(maxWidth: .infinity, minHeight: 44)
                            }
                            .buttonStyle(.plain)
                        }
                    } else {
                        GoalsListView(
                            service: service,
                            onCreate: { showCreate = true },
                            onEdit: { editingGoal = $0 },
                            onHistory: { router?.push(.goalsHistory) }
                        )
                        .refreshable { await service.refresh() }
                    }
                }
            }
        }
        .task { await service.refreshIfStale() }
        .onTabActivated(.goals) { Task { await service.refreshIfStale() } }
        .onChange(of: watchSync.finishedAt) { _, _ in
            if router?.tab == .goals { Task { await service.refresh() } }
        }
        .refreshOnReturn { Task { await service.refreshIfStale() } }
        .fullScreenCover(isPresented: $showCreate) {
            CreateGoalFlowView(service: service, existing: nil) {
                showCreate = false
            }
        }
        .fullScreenCover(item: $editingGoal) { goal in
            CreateGoalFlowView(service: service, existing: goal) {
                editingGoal = nil
            }
        }
    }
    #else
    var body: some View {
        let _ = language.revision
        ZStack {
            GoalsBackgroundView()

            Group {
                if service.isLoading && service.goals.isEmpty {
                    ProgressView()
                        .tint(.white)
                } else if service.goals.isEmpty {
                    GoalsEmptyStateView {
                        showCreate = true
                    }
                } else {
                    GoalsListView(
                        service: service,
                        onCreate: { showCreate = true },
                        onEdit: { editingGoal = $0 },
                        onHistory: { showHistory = true }
                    )
                }
            }
        }
        .task { await service.refresh() }
        .fullScreenCover(isPresented: $showCreate) {
            CreateGoalFlowView(service: service, existing: nil) {
                showCreate = false
            }
        }
        .fullScreenCover(item: $editingGoal) { goal in
            CreateGoalFlowView(service: service, existing: goal) {
                editingGoal = nil
            }
        }
        .fullScreenCover(isPresented: $showHistory) {
            GoalsHistoryView(service: service)
                .environmentObject(language)
        }
        .onChange(of: service.lastError) { _, err in
            if let err { errorAlert = err }
        }
        .alert(L10n.Goals.errorTitle, isPresented: Binding(
            get: { errorAlert != nil },
            set: { if !$0 { errorAlert = nil } }
        )) {
            Button(L10n.Goals.ok, role: .cancel) { errorAlert = nil }
        } message: {
            Text(errorAlert ?? "")
        }
    }
    #endif
}
