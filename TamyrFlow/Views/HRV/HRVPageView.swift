#if TAMYRFLOW_BETA
import SwiftUI

/// HRV detail screen. Shows measurements the watch made by itself.
struct HRVPageView: View {
    @EnvironmentObject private var language: LanguageStore
    @Environment(\.appRouter) private var router
    @ObservedObject private var store = HRVHistoryStore.shared

    @State private var period: PulsePeriod = .day
    /// How many periods back from today the chart shows.
    @State private var back = 0
    @State private var selected: HRVHistoryLogic.Point?
    @State private var today = Date()
    @State private var didStart = false

    private var calendar: Calendar { .current }

    private var window: HRVHistoryLogic.Window {
        let current = HRVHistoryLogic.window(days: period.dayCount, endingOn: today, calendar: calendar)
        return HRVHistoryLogic.shifted(current, by: -back, calendar: calendar)
    }

    var body: some View {
        MetricHRVDetailPage(store: store)
    }

    private var legacyBody: some View {
        let _ = language.revision
        let window = self.window
        let stats = HRVHistoryLogic.stats(HRVHistoryLogic.samples(store.samples, in: window), calendar: calendar)
        ZStack {
            GoalsBackgroundView()
            VStack(spacing: 0) {
                header
                    .padding(.horizontal, ProfileTheme.contentInset)
                    .padding(.top, 6)
                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        periodPills
                        mainCard(window)
                        statsCard(stats)
                        aboutCard
                    }
                    .padding(.horizontal, ProfileTheme.contentInset)
                    .padding(.top, 12)
                    .padding(.bottom, 36)
                }
                .refreshable { await WatchFullSyncService.shared.sync(.pull) }
            }
        }
        .navigationBarHidden(true)
        .onAppear {
            store.reload()
            guard !didStart else { return }
            didStart = true
            if let remembered = router?.hrvPeriod { period = remembered }
            showLatest()
        }
        .onChange(of: period) { _, next in
            router?.hrvPeriod = next
            selected = nil
            showLatest()
        }
        .onChange(of: store.samples) { _, _ in selected = nil }
        .refreshOnReturn { today = Date() }
    }

    /// Opens the period that holds the newest measurement.
    private func showLatest() {
        back = 0
        guard let latest = store.latest else { return }
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: latest.recordedAt), to: calendar.startOfDay(for: today)).day ?? 0
        back = max(0, days) / period.dayCount
    }

    private var header: some View {
        HStack {
            AppHeaderBackButton()
            Spacer(minLength: 8)
            VStack(spacing: 2) {
                Text(L10n.HRV.title)
                    .font(AppFont.interBold(17))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                Text("HRV")
                    .font(AppFont.interBold(12))
                    .foregroundStyle(HRVStyle.accent)
            }
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 8)
            Color.clear.frame(width: 44, height: 44)
        }
    }

    private var periodPills: some View {
        HStack(spacing: 8) {
            ForEach(PulsePeriod.allCases) { item in
                let isOn = period == item
                Button { period = item } label: {
                    Text(L10n.Pulse.periodLabel(item))
                        .font(AppFont.interBold(14))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 12)
                        .background {
                            if isOn {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(LinearGradient(colors: [HRVStyle.accent.opacity(0.75), ProfileTheme.accent], startPoint: .topLeading, endPoint: .bottomTrailing))
                                    .shadow(color: HRVStyle.accent.opacity(0.3), radius: 8, y: 2)
                            } else {
                                RoundedRectangle(cornerRadius: 14, style: .continuous)
                                    .fill(ProfileTheme.cardFill)
                                    .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(ProfileTheme.cardBorder, lineWidth: 1))
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }
    }

    private func mainCard(_ window: HRVHistoryLogic.Window) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                HRVIcon(size: 64)
                VStack(alignment: .leading, spacing: 5) {
                    Text(L10n.Pulse.lastMeasurement)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                    if let latest = store.latest {
                        Text(HRVStyle.value(latest.value))
                            .font(AppFont.interBold(28))
                            .foregroundStyle(.white)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                        Text(PulseFormatters.relativeDateTime(latest.recordedAt))
                            .font(AppFont.interBold(12))
                            .foregroundStyle(ProfileTheme.muted)
                    } else {
                        Text(L10n.Pulse.noData)
                            .font(AppFont.interBold(24))
                            .foregroundStyle(.white)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            rangeBar(window)

            HRVChartView(
                points: HRVHistoryLogic.points(store.samples, in: window, calendar: calendar),
                window: window,
                period: period,
                selected: $selected
            )
        }
        .hrvCard()
    }

    private func rangeBar(_ window: HRVHistoryLogic.Window) -> some View {
        let hasEarlier = store.samples.first.map { $0.recordedAt < window.start } ?? false
        let last = calendar.date(byAdding: .day, value: -1, to: window.end) ?? window.end
        let title = period == .day ? HRVStyle.day(window.start) : "\(HRVStyle.day(window.start)) – \(HRVStyle.day(last))"
        return HStack {
            step("chevron.left", L10n.HRV.previous, enabled: hasEarlier) { back += 1 }
            Text(title)
                .font(AppFont.interBold(13))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
            step("chevron.right", L10n.HRV.next, enabled: back > 0) { back -= 1 }
        }
    }

    private func step(_ icon: String, _ label: String, enabled: Bool, action: @escaping () -> Void) -> some View {
        Button {
            selected = nil
            action()
        } label: {
            Image(systemName: icon)
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(enabled ? Color.white : ProfileTheme.muted.opacity(0.35))
                .frame(width: 44, height: 36)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private func statsCard(_ stats: HRVHistoryLogic.Stats?) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            tile(L10n.HRV.average, HRVStyle.value(stats?.average))
            tile(L10n.HRV.count, stats.map { "\($0.count)" } ?? "—")
            tile(L10n.HRV.minimum, HRVStyle.value(stats?.minimum))
            tile(L10n.HRV.maximum, HRVStyle.value(stats?.maximum))
            tile(L10n.HRV.dayAverage, HRVStyle.value(stats?.dayAverage), note: "08:00–24:00")
            tile(L10n.HRV.nightAverage, HRVStyle.value(stats?.nightAverage), note: "00:00–08:00")
        }
        .hrvCard(padding: 12)
    }

    private func tile(_ title: String, _ value: String, note: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(title)
                .font(AppFont.interBold(12))
                .foregroundStyle(ProfileTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            Text(value)
                .font(AppFont.interBold(17))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
            if let note {
                Text(note)
                    .font(AppFont.interBold(11))
                    .foregroundStyle(HRVStyle.accent)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(Color.black.opacity(0.22)))
        .accessibilityElement(children: .combine)
    }

    private var aboutCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: "info.circle")
                    .font(.system(size: 17, weight: .semibold))
                    .foregroundStyle(HRVStyle.accent)
                    .accessibilityHidden(true)
                Text(L10n.HRV.aboutTitle)
                    .font(AppFont.interBold(15))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
            }
            Text(L10n.HRV.aboutBody)
                .font(AppFont.interBold(12))
                .foregroundStyle(Color.white.opacity(0.78))
                .lineSpacing(3)
                .fixedSize(horizontal: false, vertical: true)
        }
        .hrvCard()
    }
}
#endif
