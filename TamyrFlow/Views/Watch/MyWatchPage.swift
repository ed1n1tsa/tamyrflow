import SwiftUI
import VeepooBleSDK

struct MyWatchPage: View {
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

    @EnvironmentObject private var auth: AuthService

    @State private var showConnectFlow = false
    @State private var lastSyncText: String = ""
    @State private var showPulse = false
    @State private var showSteps = false
    @State private var showSettings = false
    @State private var showWatchAlerts = false
    @State private var showDialInfo = false
    @State private var showForgetConfirm = false
    #if TAMYRFLOW_BETA
    @Environment(\.appRouter) private var router
    #endif

    private var isConnected: Bool {
        vm.bleService.isWatchSessionReady
    }

    private var deviceName: String {
        if let name = vm.bleService.connectedDevice?.deviceName, !name.isEmpty {
            return name
        }
        #if TAMYRFLOW_BETA
        if !vm.bleService.pairedDeviceName.isEmpty {
            return vm.bleService.pairedDeviceName
        }
        #endif
        return "SyncWatch Pro"
    }

    private var statusLabel: String {
        #if TAMYRFLOW_BETA
        vm.bleService.linkStatusLabel
        #else
        isConnected ? L10n.Profile.connected : L10n.Profile.disconnected
        #endif
    }

    private var batteryPercent: Int? {
        vm.bleService.batteryInfo.map(\.battery)
    }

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
                    VStack(spacing: 16) {
                        deviceCard
                        statusBanner
                        functionsSection
                        settingsSection
                    }
                    .padding(.horizontal, ProfileTheme.contentInset)
                    .padding(.top, 14)
                    .padding(.bottom, 28)
                }
            }
        }
        .navigationBarHidden(true)
        #if !TAMYRFLOW_BETA
        .id(language.code)
        #endif
        .onAppear {
            vm.bleService.configureSDKIfNeeded()
            refreshSyncLabel()
            if isConnected {
                // Battery only — do not start Veepoo daily dump here (crashes some bands).
                #if TAMYRFLOW_BETA
                readBatteryWhenFree()
                #else
                Task { await vm.bleService.readBatteryAsync() }
                #endif
            }
        }
        .onChange(of: isConnected) { _, on in
            if on {
                refreshSyncLabel()
                #if TAMYRFLOW_BETA
                readBatteryWhenFree()
                #else
                Task { await vm.bleService.readBatteryAsync() }
                #endif
            }
        }
        #if !TAMYRFLOW_BETA
        .fullScreenCover(isPresented: $showConnectFlow) {
            WatchConnectFlowView {
                showConnectFlow = false
            }
            .environmentObject(vm)
            .environmentObject(language)
        }
        .navigationDestination(isPresented: $showPulse) {
            PulsePageView(auth: auth, health: vm.healthService, ble: vm.bleService)
        }
        .navigationDestination(isPresented: $showSteps) {
            VitalMetricPageView(kind: .steps, auth: auth, health: vm.healthService, ble: vm.bleService)
        }
        .navigationDestination(isPresented: $showSettings) {
            AppSettingsView()
        }
        .navigationDestination(isPresented: $showWatchAlerts) {
            AppSettingsView()
        }
        .navigationDestination(isPresented: $showDialInfo) {
            WatchFacesPageView()
        }
        #endif
        #if TAMYRFLOW_BETA
        .alert(L10n.Watch.forgetConfirm, isPresented: $showForgetConfirm) {
            Button(L10n.Watch.forgetAction, role: .destructive) {
                vm.bleService.forgetPairedWatch()
            }
            Button(L10n.Watch.cancel, role: .cancel) {}
        } message: {
            Text(L10n.Watch.forgetConfirmBody)
        }
        #endif
    }

    #if TAMYRFLOW_BETA
    private func readBatteryWhenFree() {
        // Only checks the gate: holding it could make an automatic sync skip its turn.
        guard !vm.healthService.isExclusiveMeasuring, !WatchBleGate.isBusy else { return }
        let ble = vm.bleService
        Task { await ble.readBatteryAsync() }
    }

    private var autoConnectBinding: Binding<Bool> {
        Binding(
            get: { vm.bleService.autoConnectEnabled },
            set: { vm.bleService.setAutoConnectEnabled($0) }
        )
    }
    #endif

    // MARK: - Chrome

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
            Text(L10n.Watch.screenTitle)
                .font(AppFont.interBold(17))
                .foregroundStyle(.white)
            Spacer()
            Color.clear.frame(width: headerSide, height: headerSide)
        }
    }

    // MARK: - Device card

    private var deviceCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                Image("ProfileWatch")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 72, height: 80)

                VStack(alignment: .leading, spacing: 8) {
                    Text(deviceName)
                        .font(AppFont.interBold(18))
                        .foregroundStyle(.white)
                        .lineLimit(1)

                    HStack(spacing: 6) {
                        Circle()
                            .fill(isConnected ? ProfileTheme.connected : AppTheme.danger)
                            .frame(width: 8, height: 8)
                        Text(statusLabel)
                            .font(AppFont.interBold(13))
                            .foregroundStyle(.white.opacity(0.85))
                    }

                    if isConnected {
                        Button {
                            vm.bleService.disconnect()
                        } label: {
                            Text(L10n.Watch.disconnect)
                                .font(AppFont.interBold(14))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(Capsule().fill(ProfileTheme.accent))
                        }
                        .buttonStyle(.plain)
                    } else {
                        Button {
                            #if TAMYRFLOW_BETA
                            if vm.bleService.hasSavedPairing {
                                vm.bleService.reconnectSavedWatch()
                            } else {
                                router?.present(.connectWatch)
                            }
                            #else
                            showConnectFlow = true
                            #endif
                        } label: {
                            Text(L10n.Watch.connect)
                                .font(AppFont.interBold(14))
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity)
                                .frame(height: 40)
                                .background(Capsule().fill(ProfileTheme.accent))
                        }
                        .buttonStyle(.plain)
                    }

                    #if TAMYRFLOW_BETA
                    if vm.bleService.hasSavedPairing {
                        Toggle(isOn: autoConnectBinding) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L10n.Watch.autoConnect)
                                    .font(AppFont.interBold(13))
                                    .foregroundStyle(.white)
                                Text(L10n.Watch.autoConnectSub)
                                    .font(AppFont.interBold(11))
                                    .foregroundStyle(ProfileTheme.muted)
                            }
                        }
                        .tint(ProfileTheme.accent)

                        Button {
                            showForgetConfirm = true
                        } label: {
                            Text(L10n.Watch.forget)
                                .font(AppFont.interBold(13))
                                .foregroundStyle(AppTheme.danger)
                                .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                    #endif
                }
            }

            rowSync
            rowBattery
        }
        .padding(16)
        .profileCard()
    }

    private var rowSync: some View {
        Button {
            Task {
                await vm.performPullToRefresh(auth: auth)
                refreshSyncLabel()
            }
        } label: {
            HStack(spacing: 12) {
                Image("WatchIconSync")
                    .resizable().scaledToFit().frame(width: 32, height: 32)
                Text(L10n.Watch.lastSync)
                    .font(AppFont.interBold(14))
                    .foregroundStyle(.white)
                Spacer()
                #if TAMYRFLOW_BETA
                WatchSyncStatusView(showsPrefix: false, font: AppFont.interBold(12), color: ProfileTheme.muted)
                #else
                Text(lastSyncText.isEmpty ? "—" : lastSyncText)
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.muted)
                #endif
                Image(systemName: "arrow.triangle.2.circlepath")
                    .foregroundStyle(ProfileTheme.muted)
            }
        }
        .buttonStyle(.plain)
    }

    private var rowBattery: some View {
        HStack(spacing: 12) {
            Image("WatchIconBattery")
                .resizable().scaledToFit().frame(width: 32, height: 32)
            Text(L10n.Watch.battery)
                .font(AppFont.interBold(14))
                .foregroundStyle(.white)
            Spacer()
            if let batteryPercent {
                Text("\(batteryPercent)%")
                    .font(AppFont.interBold(13))
                    .foregroundStyle(ProfileTheme.muted)
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.12))
                        Capsule()
                            .fill(Color.green)
                            .frame(width: geo.size.width * CGFloat(batteryPercent) / 100)
                    }
                }
                .frame(width: 72, height: 6)
            } else {
                Text(isConnected ? "…" : "—")
                    .font(AppFont.interBold(13))
                    .foregroundStyle(ProfileTheme.muted)
            }
        }
    }

    // MARK: - Banner

    private var statusBanner: some View {
        HStack(spacing: 14) {
            Image(isConnected ? "WatchSuccess" : "WatchBannerPhoneWatch")
                .resizable()
                .scaledToFit()
                .frame(width: 72, height: 56)

            VStack(alignment: .leading, spacing: 6) {
                Text(isConnected ? L10n.Watch.bannerConnectedTitle : L10n.Watch.bannerDisconnectedTitle)
                    .font(AppFont.interBold(15))
                    .foregroundStyle(.white)
                Text(isConnected ? L10n.Watch.bannerConnectedSub : L10n.Watch.bannerDisconnectedSub)
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .profileCard()
    }

    // MARK: - Functions / settings stubs

    private var functionsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Watch.functionsTitle)
                .font(AppFont.interBold(16))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)

            // Fixed equal cells so columns/rows stay level.
            Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    featureTile(
                        asset: "GoalIconSteps",
                        title: L10n.Watch.featActivity,
                        sub: L10n.Watch.featActivitySub
                    ) {
#if TAMYRFLOW_BETA
router?.switchTab(.activity)
#else
showSteps = true
#endif
}
                    featureTile(
                        systemImage: "heart.fill",
                        tint: .red,
                        title: L10n.Watch.featHeart,
                        sub: L10n.Watch.featHeartSub
                    ) {
#if TAMYRFLOW_BETA
router?.push(.pulse)
#else
showPulse = true
#endif
}
                }
            }
        }
    }

    private func featureTile(
        asset: String? = nil,
        systemImage: String? = nil,
        tint: Color = ProfileTheme.accent,
        title: String,
        sub: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    if let asset {
                        Image(asset).resizable().scaledToFit().frame(width: 36, height: 36)
                    } else if let systemImage {
                        Image(systemName: systemImage)
                            .font(.system(size: 16, weight: .bold))
                            .foregroundStyle(tint)
                            .frame(width: 36, height: 36)
                            .background(Circle().fill(tint.opacity(0.18)))
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ProfileTheme.muted)
                }
                .frame(height: 36)

                Text(title)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)

                Text(sub)
                    .font(AppFont.interBold(11))
                    .foregroundStyle(ProfileTheme.muted)
                    .multilineTextAlignment(.leading)
                    .lineLimit(2)
                    .frame(maxWidth: .infinity, minHeight: 30, alignment: .topLeading)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
            .profileCard()
        }
        .buttonStyle(.plain)
        .gridCellUnsizedAxes([.vertical])
    }

    private var settingsSection: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L10n.Watch.settingsTitle)
                .font(AppFont.interBold(16))
                .foregroundStyle(.white)

            VStack(spacing: 0) {
                settingsRow(asset: "WatchIconFaces", title: L10n.Watch.setFaces, sub: nil) {
                    #if TAMYRFLOW_BETA
                    router?.push(.watchFaces)
                    #else
                    showDialInfo = true
                    #endif
                }
                divider
                #if TAMYRFLOW_BETA
                settingsRow(
                    asset: "WatchIconBell",
                    title: L10n.Notifications.title,
                    sub: L10n.Nav.notificationsSub
                ) {
                    router?.push(.notifications)
                }
                divider
                settingsRow(
                    asset: "WatchIconSettings",
                    title: L10n.Watch.setSync,
                    sub: L10n.Watch.setSyncSub
                ) {
                    router?.push(.syncSettings)
                }
                #else
                settingsRow(
                    asset: "WatchIconBell",
                    title: L10n.Watch.setNotifications,
                    sub: L10n.Watch.setNotificationsSub
                ) {
                    showWatchAlerts = true
                }
                divider
                settingsRow(
                    asset: "WatchIconSettings",
                    title: L10n.Watch.setSync,
                    sub: L10n.Watch.setSyncSub
                ) {
                    showSettings = true
                }
                #endif
            }
            .profileCard()
        }
    }

    private var divider: some View {
        Rectangle().fill(ProfileTheme.rowDivider).frame(height: 0.5).padding(.leading, 58)
    }

    private func settingsRow(
        asset: String,
        title: String,
        sub: String?,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Image(asset).resizable().scaledToFit().frame(width: 36, height: 36)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(AppFont.interBold(14))
                        .foregroundStyle(.white)
                    if let sub {
                        Text(sub)
                            .font(AppFont.interBold(11))
                            .foregroundStyle(ProfileTheme.muted)
                    }
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .foregroundStyle(ProfileTheme.muted)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            #if TAMYRFLOW_BETA
            .contentShape(Rectangle())
            #endif
        }
        .buttonStyle(.plain)
    }

    private func refreshSyncLabel() {
        let f = DateFormatter()
        #if TAMYRFLOW_BETA
        f.locale = Locale(identifier: LanguageStoreBootstrap.code)
        #else
        f.locale = Locale(identifier: LanguageStoreBootstrap.bundle.preferredLocalizations.first ?? "ru")
        #endif
        f.dateFormat = "HH:mm"
        if isConnected {
            lastSyncText = String(format: L10n.Watch.todayTime, f.string(from: Date()))
        } else {
            lastSyncText = L10n.Watch.neverSynced
        }
    }
}
