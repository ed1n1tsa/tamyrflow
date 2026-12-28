#if TAMYRFLOW_BETA
import SwiftUI

/// Local check of stored HRV and stress. Measured values stay on this screen.
struct HRVDiagnosticsView: View {
    @EnvironmentObject private var vm: BluetoothViewModel
    @EnvironmentObject private var language: LanguageStore
    @State private var snapshot: HRVDiagnosticsSnapshot?

    var body: some View {
        let _ = language.revision
        ZStack {
            ProfileSetupBackground()

            VStack(spacing: 0) {
                HStack {
                    AppHeaderBackButton()
                    Spacer(minLength: 8)
                    Text(L10n.HRVDiag.title)
                        .font(AppFont.interBold(17))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .accessibilityAddTraits(.isHeader)
                    Spacer(minLength: 8)
                    Color.clear.frame(width: 44, height: 44)
                }
                .padding(.horizontal, ProfileTheme.contentInset)
                .padding(.top, 6)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        note(L10n.HRVDiag.intro)
                        refreshButton
                        if let snapshot {
                            note(String(format: L10n.HRVDiag.readAtFormat, PulseFormatters.shortDateTime(snapshot.readAt)))
                            content(snapshot)
                        }
                    }
                    .padding(.horizontal, ProfileTheme.contentInset)
                    .padding(.top, 14)
                    .padding(.bottom, 32)
                }
            }
        }
        .navigationBarHidden(true)
        .onAppear { refresh() }
    }

    private func refresh() {
        snapshot = HRVDiagnosticsService.read(ble: vm.bleService)
    }

    @ViewBuilder
    private func content(_ s: HRVDiagnosticsSnapshot) -> some View {
        let c = s.capabilities
        if s.hrv == nil {
            note(s.source == .noDevice ? L10n.HRVDiag.noDevice : L10n.HRVDiag.readFailed)
        } else if s.source == .paired {
            note(L10n.HRVDiag.offline)
        }

        section("HRV")
        card {
            row(L10n.HRVDiag.support, support(HRVDiagnosticsLogic.hrvSupported(c.hrvType)))
            row(L10n.HRVDiag.hrvSwitch, L10n.Monitoring.state(c.hrvSwitch))
            if let hrv = s.hrv {
                ForEach(hrv.days, id: \.start) { day in
                    row(dayLabel(day.start), String(format: L10n.HRVDiag.dayCountFormat, day.valid, day.rows))
                }
                row(L10n.HRVDiag.last, ms(hrv.last?.value))
                row(L10n.HRVDiag.lastTime, hrv.last.map { PulseFormatters.shortDateTime($0.date) } ?? L10n.HRVDiag.none)
                row(L10n.HRVDiag.minimum, ms(hrv.minimum))
                row(L10n.HRVDiag.maximum, ms(hrv.maximum))
                row(L10n.HRVDiag.average, ms(hrv.average))
                row(L10n.HRVDiag.interval, hrv.usualInterval.map { String(format: L10n.Monitoring.minutesFormat, $0) } ?? L10n.HRVDiag.unknown)
                row(L10n.HRVDiag.daytime, "\(hrv.dayCount)")
                row(L10n.HRVDiag.nighttime, "\(hrv.nightCount)")
            }
        }
        note(L10n.HRVDiag.metricNote)

        section(L10n.HRVDiag.stress)
        card {
            row(L10n.HRVDiag.support, support(HRVDiagnosticsLogic.stressSupported(c.stressType)))
            row(L10n.HRVDiag.stressSwitch, L10n.Monitoring.state(c.stressSwitch))
            if let stress = s.stress {
                row(L10n.HRVDiag.stressRecords, String(format: L10n.HRVDiag.stressCountFormat, stress.nonZero, stress.rows))
            }
        }
    }

    private var refreshButton: some View {
        Button(action: refresh) {
            Text(L10n.HRVDiag.refresh)
                .font(AppFont.interBold(15))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 50)
                .background(Capsule().fill(ProfileTheme.accent))
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func support(_ value: Bool?) -> String {
        guard let value else { return L10n.HRVDiag.unknown }
        return value ? L10n.HRVDiag.supported : L10n.HRVDiag.unsupported
    }

    private func ms(_ value: Double?) -> String {
        guard let value else { return L10n.HRVDiag.none }
        return String(format: L10n.HRVDiag.msFormat, Int(value.rounded()))
    }

    private func dayLabel(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: language.code.bundleCode)
        formatter.setLocalizedDateFormatFromTemplate("d MMM")
        return formatter.string(from: date)
    }

    private func section(_ text: String) -> some View {
        Text(text)
            .font(AppFont.interBold(13))
            .foregroundStyle(ProfileTheme.muted)
            .padding(.top, 6)
            .accessibilityAddTraits(.isHeader)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(AppFont.interBold(12))
            .foregroundStyle(ProfileTheme.muted)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func card<Content: View>(@ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 12, content: content)
            .padding(14)
            .profileCard()
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            Text(title)
                .font(AppFont.interBold(13))
                .foregroundStyle(ProfileTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Text(value)
                .font(AppFont.interBold(14))
                .foregroundStyle(.white)
                .multilineTextAlignment(.trailing)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
