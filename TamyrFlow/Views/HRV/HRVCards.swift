#if TAMYRFLOW_BETA
import SwiftUI

/// Full-width HRV card of the home screen.
struct HRVHomeCard: View {
    @ObservedObject private var store = HRVHistoryStore.shared
    @Environment(\.locale) private var appLocale

    var body: some View {
        let _ = appLocale
        HStack(spacing: 14) {
            HRVIcon()
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    Text(L10n.HRV.title)
                        .font(AppFont.interBold(13))
                        .foregroundStyle(ProfileTheme.muted)
                        .lineLimit(2)
                        .minimumScaleFactor(0.85)
                    Text("HRV")
                        .font(AppFont.interBold(10))
                        .foregroundStyle(HRVStyle.accent)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(HRVStyle.accent.opacity(0.14)))
                        .fixedSize()
                }
                if let latest = store.latest {
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text(HRVStyle.number(latest.value))
                            .font(AppFont.interBold(24))
                            .foregroundStyle(.white)
                        Text(L10n.HRV.unit)
                            .font(AppFont.interBold(12))
                            .foregroundStyle(ProfileTheme.muted)
                    }
                    Text(PulseFormatters.relativeDateTime(latest.recordedAt))
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .lineLimit(1)
                        .minimumScaleFactor(0.8)
                } else {
                    Text(L10n.Home.noData)
                        .font(AppFont.interBold(22))
                        .foregroundStyle(.white)
                    Text(L10n.HRV.emptyHint)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            if store.samples.count > 1 {
                HRVSparkline(points: HRVHistoryLogic.recentPoints(store.samples))
                    .frame(width: 84, height: 48)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(red: 6 / 255, green: 18 / 255, blue: 40 / 255).opacity(0.78))
                .overlay(
                    RoundedRectangle(cornerRadius: 18, style: .continuous)
                        .strokeBorder(LinearGradient(
                            colors: [ProfileTheme.cardBorder.opacity(0.95), ProfileTheme.cardBorder.opacity(0.35)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        ), lineWidth: 1)
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}

/// HRV row of the indicators list for the chosen period.
struct HRVIndicatorCard: View {
    let days: Int
    let rangeEnd: Date
    @ObservedObject private var store = HRVHistoryStore.shared
    @Environment(\.locale) private var appLocale

    var body: some View {
        let _ = appLocale
        let calendar = Calendar.current
        let window = HRVHistoryLogic.window(days: days, endingOn: rangeEnd, calendar: calendar)
        let summary = HRVHistoryLogic.periodSummary(store.samples, window: window, calendar: calendar)
        HStack(alignment: .center, spacing: 12) {
            HRVIcon()
            VStack(alignment: .leading, spacing: 8) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(L10n.HRV.title)
                        .font(AppFont.interBold(16))
                        .foregroundStyle(.white)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                    Text("HRV · \(L10n.HRV.unit)")
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .lineLimit(1)
                }
                Text(summary.average.map { HRVStyle.number($0) } ?? "—")
                    .font(AppFont.interBold(28))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                if let change = summary.changePercent {
                    Text(String(format: L10n.HRV.changeFormat, HRVStyle.change(change)))
                        .font(AppFont.interBold(11))
                        .foregroundStyle(HRVStyle.accent)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.top, -4)
                } else if summary.average != nil {
                    Text(L10n.HRV.periodAverage)
                        .font(AppFont.interBold(11))
                        .foregroundStyle(ProfileTheme.muted)
                        .padding(.top, -4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            HRVSparkline(points: HRVHistoryLogic.dailyPoints(summary.days, calendar: calendar))
                .frame(width: 96, height: 52)
                .layoutPriority(2)

            Image(systemName: "chevron.right")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(ProfileTheme.muted.opacity(0.55))
                .frame(width: 10)
        }
        .padding(.leading, 14)
        .padding(.trailing, 12)
        .padding(.vertical, 16)
        .frame(minHeight: 104)
        .background(
            RoundedRectangle(cornerRadius: 20, style: .continuous)
                .fill(LinearGradient(
                    colors: [
                        Color(red: 10 / 255, green: 28 / 255, blue: 56 / 255).opacity(0.92),
                        Color(red: 6 / 255, green: 20 / 255, blue: 42 / 255).opacity(0.88)
                    ],
                    startPoint: .topLeading, endPoint: .bottomTrailing
                ))
                .overlay(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .strokeBorder(LinearGradient(
                            colors: [ProfileTheme.cardBorder.opacity(0.95), ProfileTheme.cardBorder.opacity(0.35)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        ), lineWidth: 1)
                )
        )
        .contentShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
#endif
