import SwiftUI

/// App + watch preferences in Profile visual language (replaces stub Settings).
struct AppSettingsView: View {
    @EnvironmentObject private var vm: BluetoothViewModel
    @EnvironmentObject private var language: LanguageStore
    @Environment(\.dismiss) private var dismiss
    private var headerSide: CGFloat {
        #if TAMYRFLOW_BETA
        44
        #else
        36
        #endif
    }

    @State private var toast: String?
    @State private var showAppleHealth = false
    #if DEBUG
    @State private var showWatchDiagnostics = false
    #endif
    #if TAMYRFLOW_BETA
    @ObservedObject private var betaSync = BetaSleepSyncService.shared
    @ObservedObject private var fullSync = WatchFullSyncService.shared
    @ObservedObject private var manualStore = ManualStoreCheckService.shared
    @Environment(\.appRouter) private var router
    var focus: Focus?

    enum Focus { case sync }
    #endif

    var body: some View {
        #if TAMYRFLOW_BETA
        let _ = language.revision
        #endif
        ZStack {
            ProfileSetupBackground()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, ProfileTheme.contentInset)
                    .padding(.top, 6)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        #if TAMYRFLOW_BETA
                        if focus == .sync {
                            sectionTitle(L10n.Watch.setSync)
                            betaAutoSyncCard
                            betaFullSyncCard
                            sectionTitle(L10n.Monitoring.section)
                            WatchMonitoringCard()
                            sectionTitle(L10n.Settings.timeCard)
                            timeCard
                        } else {
                            sectionTitle(L10n.Settings.appleHealthSection)
                            appleHealthCard
                            sectionTitle(L10n.Settings.languageSection)
                            languageCard
                            sectionTitle(L10n.Settings.devicePrefs)
                            deviceCard
                            sectionTitle(L10n.Settings.timeCard)
                            timeCard
                            sectionTitle(L10n.Monitoring.section)
                            WatchMonitoringCard()
                            sectionTitle(L10n.BetaTest.section)
                            betaTestingCard
                            betaBluetoothCard
                            betaAutoSyncCard
                            betaFullSyncCard
                            betaManualStoreCard
                            betaHRVCard
                        }
                        #else
                        sectionTitle(L10n.Settings.appleHealthSection)
                        appleHealthCard

                        sectionTitle(L10n.Settings.languageSection)
                        languageCard

                        sectionTitle(L10n.Settings.devicePrefs)
                        deviceCard

                        sectionTitle(L10n.Settings.timeCard)
                        timeCard

                        #if TAMYRFLOW_BETA
                        sectionTitle(L10n.Monitoring.section)
                        WatchMonitoringCard()
                        #endif

                        #if DEBUG
                        sectionTitle("Диагностика часов")
                        watchDiagnosticsCard
                        #endif

                        #if TAMYRFLOW_BETA
                        sectionTitle(L10n.BetaTest.section)
                        betaTestingCard
                        betaBluetoothCard
                        betaAutoSyncCard
                        betaFullSyncCard
                        betaManualStoreCard
                        #endif
                        #endif
                    }
                    .padding(.horizontal, ProfileTheme.contentInset)
                    .padding(.top, 14)
                    .padding(.bottom, 32)
                }
            }

            if let toast {
                VStack {
                    Spacer()
                    Text(toast)
                        .font(AppFont.interBold(13))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .background(
                            Capsule().fill(Color(red: 0.05, green: 0.18, blue: 0.12).opacity(0.95))
                        )
                        .padding(.bottom, 28)
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .navigationBarHidden(true)
        #if !TAMYRFLOW_BETA
        .id(language.code)
        #endif
        #if !TAMYRFLOW_BETA
        .navigationDestination(isPresented: $showAppleHealth) {
            AppleHealthSettingsView()
        }
        #endif
        #if DEBUG
        .navigationDestination(isPresented: $showWatchDiagnostics) {
            WatchDiagnosticsView()
        }
        #endif
    }

    #if DEBUG
    private var watchDiagnosticsCard: some View {
        Button { showWatchDiagnostics = true } label: {
            HStack(spacing: 12) {
                Image(systemName: "stethoscope")
                    .foregroundStyle(ProfileTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(ProfileTheme.accent.opacity(0.16)))
                VStack(alignment: .leading, spacing: 4) {
                    Text("Диагностика часов")
                        .font(AppFont.interBold(15))
                        .foregroundStyle(.white)
                    Text("DEBUG: флаги сна, стресса, HRV и автомониторинга")
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(ProfileTheme.muted)
            }
            .padding(14)
            .profileCard()
        }
        .buttonStyle(.plain)
    }
    #endif

    #if TAMYRFLOW_BETA
    private var betaTestingCard: some View {
        ShareLink(item: ReportExport(kind: .sleep, ble: vm.bleService), preview: SharePreview(L10n.BetaTest.share)) {
            HStack(spacing: 12) {
                Image(systemName: "square.and.arrow.up")
                    .foregroundStyle(ProfileTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(ProfileTheme.accent.opacity(0.16)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.BetaTest.share)
                        .font(AppFont.interBold(15))
                        .foregroundStyle(.white)
                    Text(L10n.BetaTest.shareSub)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(14)
            .profileCard()
        }
        .buttonStyle(.plain)
    }

    private var betaAutoSyncCard: some View {
        Toggle(isOn: Binding(get: { fullSync.autoSyncEnabled }, set: { fullSync.setAutoSyncEnabled($0) })) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.BetaTest.autoSync)
                    .font(AppFont.interBold(15))
                    .foregroundStyle(.white)
                Text(fullSync.isPausedForSafety ? L10n.BetaTest.autoSyncPaused : L10n.BetaTest.autoSyncSub)
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .tint(ProfileTheme.accent)
        .padding(14)
        .profileCard()
    }

    private var betaManualStoreCard: some View {
        Button {
            Task { await manualStore.run() }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "tray.and.arrow.down")
                    .foregroundStyle(ProfileTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(ProfileTheme.accent.opacity(0.16)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.BetaTest.manualStore)
                        .font(AppFont.interBold(15))
                        .foregroundStyle(.white)
                    Text(manualStoreDetail)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if manualStore.isRunning { ProgressView().tint(.white) }
            }
            .padding(14)
            .profileCard()
        }
        .buttonStyle(.plain)
        .disabled(manualStore.isRunning)
    }

    private var manualStoreDetail: String {
        guard manualStore.finishedAt != nil, !manualStore.isRunning else { return L10n.BetaTest.manualStoreSub }
        if manualStore.refusal != nil { return L10n.BetaTest.fullSyncFailed }
        return String(format: L10n.BetaTest.manualStoreFoundFormat, manualStore.foundRecords)
    }

    private var betaFullSyncCard: some View {
        Button {
            Task { await fullSync.sync(.manualCheck) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(ProfileTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(ProfileTheme.accent.opacity(0.16)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.BetaTest.fullSync)
                        .font(AppFont.interBold(15))
                        .foregroundStyle(.white)
                    Text(fullSyncDetail)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                if fullSync.isRunning {
                    ProgressView().tint(.white)
                }
            }
            .padding(14)
            .profileCard()
        }
        .buttonStyle(.plain)
        .disabled(fullSync.isRunning)
    }

    private var fullSyncDetail: String {
        if fullSync.isRunning {
            let progress = fullSync.stages.last.map { " \(fullSync.stages.count) · \($0.progress)%" } ?? ""
            return L10n.BetaTest.fullSyncRunning + progress
        }
        switch fullSync.outcome {
        case .complete: return L10n.BetaTest.fullSyncComplete
        case .partial: return L10n.BetaTest.fullSyncPartial
        case .timeout: return L10n.BetaTest.fullSyncTimeout
        case .failed: return L10n.BetaTest.fullSyncFailed
        case nil: return L10n.BetaTest.fullSyncSub
        }
    }

    private var betaHRVCard: some View {
        Button {
            router?.push(.hrvDiagnostics)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "waveform.path.ecg")
                    .foregroundStyle(ProfileTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(ProfileTheme.accent.opacity(0.16)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.HRVDiag.title)
                        .font(AppFont.interBold(15))
                        .foregroundStyle(.white)
                    Text(L10n.HRVDiag.entrySub)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(ProfileTheme.muted)
            }
            .padding(14)
            .profileCard()
        }
        .buttonStyle(.plain)
    }

    private var betaBluetoothCard: some View {
        ShareLink(item: ReportExport(kind: .bluetooth, ble: vm.bleService), preview: SharePreview(L10n.BetaTest.bleReport)) {
            HStack(spacing: 12) {
                Image(systemName: "dot.radiowaves.left.and.right")
                    .foregroundStyle(ProfileTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(ProfileTheme.accent.opacity(0.16)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.BetaTest.bleReport)
                        .font(AppFont.interBold(15))
                        .foregroundStyle(.white)
                    Text(L10n.BetaTest.bleReportSub)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
            }
            .padding(14)
            .profileCard()
        }
        .buttonStyle(.plain)
    }
    #endif

    private var appleHealthCard: some View {
        Button {
#if TAMYRFLOW_BETA
router?.push(.appleHealth)
#else
showAppleHealth = true
#endif
} label: {
            HStack(spacing: 12) {
                Image(systemName: "heart.text.square.fill")
                    .foregroundStyle(ProfileTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(ProfileTheme.accent.opacity(0.16)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Settings.appleHealthRow)
                        .font(AppFont.interBold(15))
                        .foregroundStyle(.white)
                    Text(L10n.Settings.appleHealthRowSub)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(ProfileTheme.muted)
            }
            .padding(14)
            .profileCard()
        }
        .buttonStyle(.plain)
    }

    private var topBar: some View {
        HStack {
            #if TAMYRFLOW_BETA
            AppHeaderBackButton()
            #else
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            #endif
            Spacer()
            #if TAMYRFLOW_BETA
            Text(focus == .sync ? L10n.Watch.setSync : L10n.Settings.title)
                .font(AppFont.interBold(17))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            #else
            Text(L10n.Settings.title)
                .font(AppFont.interBold(17))
                .foregroundStyle(.white)
            #endif
            Spacer()
            Color.clear.frame(width: headerSide, height: headerSide)
        }
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(AppFont.interBold(13))
            .foregroundStyle(ProfileTheme.muted)
            .padding(.top, 4)
    }

    private var languageCard: some View {
        VStack(spacing: 0) {
            ForEach(Array(AppLanguageCode.allCases.enumerated()), id: \.element.id) { index, code in
                Button {
                    language.set(code)
                    flash(L10n.Settings.languageSaved)
                } label: {
                    HStack(spacing: 12) {
                        Text(code.nativeName)
                            .font(AppFont.interBold(15))
                            .foregroundStyle(.white)
                        Text(code.shortLabel)
                            .font(AppFont.interBold(12))
                            .foregroundStyle(ProfileTheme.muted)
                        Spacer(minLength: 0)
                        if language.code == code {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(ProfileTheme.accent)
                        } else {
                            Color.clear.frame(width: 20, height: 20)
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 14)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if index < AppLanguageCode.allCases.count - 1 {
                    Rectangle().fill(ProfileTheme.rowDivider).frame(height: 0.5).padding(.leading, 16)
                }
            }
        }
        .profileCard()
    }

    private var deviceCard: some View {
        VStack(spacing: 0) {
            toggleRow(L10n.Settings.metric, systemImage: "ruler", isOn: $vm.useMetric)
            divider
            toggleRow(L10n.Settings.time24, systemImage: "clock", isOn: $vm.use24h)

            Button {
                vm.applyDeviceTogglesToWatch()
                flash(L10n.Settings.togglesApplied)
            } label: {
                Text(L10n.Settings.applyToggles)
                    .font(AppFont.interBold(14))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(Capsule().fill(ProfileTheme.accent))
            }
            .buttonStyle(.plain)
            .padding(14)
        }
        .profileCard()
    }

    private var timeCard: some View {
        Button {
            vm.healthService.syncTime()
            flash(L10n.Settings.timeSynced)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "clock.arrow.2.circlepath")
                    .foregroundStyle(ProfileTheme.accent)
                    .frame(width: 36, height: 36)
                    .background(Circle().fill(ProfileTheme.accent.opacity(0.16)))
                VStack(alignment: .leading, spacing: 4) {
                    Text(L10n.Settings.syncTimeBand)
                        .font(AppFont.interBold(15))
                        .foregroundStyle(.white)
                    Text(L10n.Settings.timeCardSub)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(ProfileTheme.muted)
            }
            .padding(14)
            .profileCard()
        }
        .buttonStyle(.plain)
    }

    private func toggleRow(_ title: String, systemImage: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            HStack(spacing: 12) {
                Image(systemName: systemImage)
                    .foregroundStyle(ProfileTheme.accent)
                    .frame(width: 28)
                Text(title)
                    .font(AppFont.interBold(14))
                    .foregroundStyle(.white)
            }
        }
        .tint(ProfileTheme.accent)
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var divider: some View {
        Rectangle().fill(ProfileTheme.rowDivider).frame(height: 0.5).padding(.leading, 56)
    }

    private func flash(_ text: String) {
        withAnimation { toast = text }
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation { toast = nil }
        }
    }
}
