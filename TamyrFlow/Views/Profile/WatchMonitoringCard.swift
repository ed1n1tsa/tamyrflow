#if TAMYRFLOW_BETA
import SwiftUI

/// Automatic measurements made by the watch itself. A switch changes only after the watch confirms it.
struct WatchMonitoringCard: View {
    @EnvironmentObject private var vm: BluetoothViewModel
    @ObservedObject private var monitoring = WatchMonitoringService.shared

    #if TAMYRFLOW_BETA
    @Environment(\.locale) private var appLocale
    #endif

    var body: some View {
        #if TAMYRFLOW_BETA
        let _ = appLocale
        #endif
        VStack(alignment: .leading, spacing: 0) {
            Text(L10n.Monitoring.intro)
                .font(AppFont.interBold(12))
                .foregroundStyle(ProfileTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)

            if !vm.bleService.isWatchSessionReady {
                note(L10n.Monitoring.notConnected)
            } else if monitoring.isLoading {
                HStack { Spacer(); ProgressView().tint(.white); Spacer() }.padding(14)
            } else if monitoring.visibleSettings.isEmpty || [.timeout, .failed, .notRead].contains(monitoring.configRead) {
                note(L10n.Monitoring.notRead)
            } else {
                ForEach(monitoring.visibleSettings) { setting in
                    divider
                    row(setting)
                }
                if monitoring.hrv != .unsupported {
                    divider
                    status(L10n.HRV.monitoring, monitoring.hrv)
                }
                if monitoring.wearDetection != .unsupported {
                    divider
                    status(L10n.Monitoring.wear, monitoring.wearDetection)
                }
            }
        }
        .profileCard()
        .task(id: vm.bleService.isWatchSessionReady) { await monitoring.load() }
    }

    @ViewBuilder
    private func row(_ setting: WatchMonitoringService.Setting) -> some View {
        let isBusy = monitoring.busyMetric == setting.metric
        if setting.isEditable, setting.state == .enabled || setting.state == .disabled {
            VStack(alignment: .leading, spacing: 8) {
                Toggle(isOn: Binding(
                    get: { setting.state == .enabled },
                    set: { value in Task { await monitoring.setEnabled(setting.metric, value) } }
                )) {
                    HStack(spacing: 8) {
                        title(L10n.Monitoring.title(setting.metric))
                        if isBusy { ProgressView().controlSize(.mini).tint(.white) }
                    }
                }
                .tint(ProfileTheme.accent)
                .disabled(monitoring.busyMetric != nil)

                if let interval = setting.intervalMinutes, !setting.intervalOptions.isEmpty {
                    Picker(L10n.Monitoring.interval, selection: Binding(
                        get: { interval },
                        set: { value in Task { await monitoring.setInterval(setting.metric, minutes: value) } }
                    )) {
                        ForEach(setting.intervalOptions, id: \.self) { Text(String(format: L10n.Monitoring.minutesFormat, $0)).tag($0) }
                    }
                    .pickerStyle(.menu)
                    .tint(.white)
                    .disabled(monitoring.busyMetric != nil || setting.state != .enabled)
                }
                if monitoring.failedMetric == setting.metric {
                    Text(L10n.Monitoring.notConfirmed)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(Color.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
        } else {
            status(L10n.Monitoring.title(setting.metric), setting.state)
        }
    }

    private func status(_ name: String, _ state: WatchMonitoringService.SwitchState) -> some View {
        HStack(spacing: 12) {
            title(name)
            Spacer(minLength: 8)
            Text(L10n.Monitoring.state(state))
                .font(AppFont.interBold(13))
                .foregroundStyle(ProfileTheme.muted)
                .multilineTextAlignment(.trailing)
        }
        .padding(14)
    }

    private func title(_ text: String) -> some View {
        Text(text)
            .font(AppFont.interBold(15))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(AppFont.interBold(13))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .padding([.horizontal, .bottom], 14)
    }

    private var divider: some View {
        Rectangle().fill(ProfileTheme.rowDivider).frame(height: 0.5).padding(.leading, 14)
    }
}
#endif
