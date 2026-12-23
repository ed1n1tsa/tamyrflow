#if TAMYRFLOW_BETA
import SwiftUI

struct SleepMetricPageView: View {
    @ObservedObject private var sync = BetaSleepSyncService.shared
    @EnvironmentObject private var language: LanguageStore

    var body: some View {
        ZStack {
            GoalsBackgroundView()
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    Text(L10n.SleepScreen.title)
                        .font(AppFont.interBold(32))
                        .foregroundStyle(.white)

                    datePicker
                    statusBlock
                    metricsBlock
                    chartBlock

                    Button {
                        Task { await sync.synchronize() }
                    } label: {
                        HStack {
                            if sync.isSyncing { ProgressView().tint(.white) }
                            Text(L10n.SleepScreen.sync)
                                .font(AppFont.interBold(15))
                        }
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity)
                        .frame(height: 48)
                        .background(Capsule().fill(ProfileTheme.accent))
                    }
                    .buttonStyle(.plain)
                    .disabled(sync.isSyncing)
                }
                .padding(.horizontal, ProfileTheme.contentInset)
                .padding(.top, 12)
                .padding(.bottom, 32)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .id(language.code)
        .onAppear { sync.loadSelectedDateFromDatabase() }
        .onChange(of: sync.selectedDate) { _, _ in
            sync.loadSelectedDateFromDatabase()
        }
    }

    private var datePicker: some View {
        Picker(L10n.SleepScreen.date, selection: $sync.selectedDate) {
            ForEach(sync.availableDates, id: \.self) { date in
                Text(Self.label(date)).tag(date)
            }
        }
        .pickerStyle(.menu)
        .tint(.white)
    }

    private var statusBlock: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L10n.SleepScreen.statusTitle)
                .font(AppFont.interBold(13))
                .foregroundStyle(ProfileTheme.muted)
            Text(L10n.SleepScreen.status(sync.status))
                .font(AppFont.interBold(15))
                .foregroundStyle(.white)
            if sync.status == .noData || (sync.snapshot.loadedFromDatabase && sync.snapshot.segments.isEmpty && sync.status != .failed && sync.status != .timeout && sync.status != .syncing) {
                Text(L10n.SleepScreen.noData)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(ProfileTheme.muted)
            }
            if sync.status == .failed || sync.status == .timeout || sync.status == .disconnected || sync.status == .refused {
                Text(L10n.SleepScreen.syncError)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(ProfileTheme.muted)
            }
        }
        .padding(14)
        .profileCard()
    }

    private var metricsBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let segment = sync.snapshot.segments.first, sync.snapshot.segments.count == 1 {
                metricRows(segment)
            } else if sync.snapshot.segments.isEmpty {
                Text(sync.snapshot.loadedFromDatabase ? L10n.SleepScreen.noData : L10n.SleepScreen.notLoaded)
                    .font(AppFont.interBold(14))
                    .foregroundStyle(ProfileTheme.muted)
            } else {
                ForEach(sync.snapshot.segments) { segment in
                    metricRows(segment)
                }
            }
        }
        .padding(14)
        .profileCard()
    }

    private func metricRows(_ segment: BetaSleepSyncService.Segment) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            metric(L10n.SleepScreen.duration, minutes: segment.totalMinutes)
            metricText(L10n.SleepScreen.fallAsleep, segment.fallAsleep)
            metricText(L10n.SleepScreen.wake, segment.wake)
            metric(L10n.SleepScreen.deep, minutes: segment.deepMinutes)
            metric(L10n.SleepScreen.light, minutes: segment.lightMinutes)
            metric(L10n.SleepScreen.rem, minutes: segment.remMinutes)
            metric(L10n.SleepScreen.awakeMinutes, minutes: segment.awakeMinutes)
            if let count = segment.awakeCount {
                metricText(L10n.SleepScreen.awakenings, "\(count)")
            }
        }
    }

    private var chartBlock: some View {
        let phases = sync.snapshot.segments.flatMap(\.phases)
        return VStack(alignment: .leading, spacing: 8) {
            Text(L10n.SleepScreen.chart)
                .font(AppFont.interBold(13))
                .foregroundStyle(ProfileTheme.muted)
            if phases.isEmpty {
                Text(L10n.SleepScreen.noChart)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(ProfileTheme.muted)
            } else {
                SleepPhaseChart(points: phases)
                    .frame(height: 72)
                Text(L10n.SleepScreen.chartLegend)
                    .font(AppFont.interBold(11))
                    .foregroundStyle(ProfileTheme.muted)
            }
        }
        .padding(14)
        .profileCard()
    }

    @ViewBuilder
    private func metric(_ title: String, minutes: Int?) -> some View {
        if let minutes {
            metricText(title, L10n.SleepScreen.minutes(minutes))
        }
    }

    @ViewBuilder
    private func metricText(_ title: String, _ value: String?) -> some View {
        if let value {
            HStack {
                Text(title)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(ProfileTheme.muted)
                Spacer()
                Text(value)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(.white)
            }
        }
    }

    private static func label(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: LanguageStoreBootstrap.code)
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}

private struct SleepPhaseChart: View {
    let points: [BetaSleepSyncService.PhasePoint]

    var body: some View {
        GeometryReader { geo in
            let width = max(geo.size.width / CGFloat(max(points.count, 1)), 1)
            HStack(alignment: .bottom, spacing: 0) {
                ForEach(points) { point in
                    Rectangle()
                        .fill(color(point.stage))
                        .frame(width: width, height: height(point.stage, in: geo.size.height))
                }
            }
        }
    }

    private func height(_ stage: Int?, in maxHeight: CGFloat) -> CGFloat {
        switch stage {
        case 0: return maxHeight
        case 1: return maxHeight * 0.72
        case 2: return maxHeight * 0.48
        case 3: return maxHeight * 0.32
        case 4: return maxHeight * 0.2
        default: return maxHeight * 0.08
        }
    }

    private func color(_ stage: Int?) -> Color {
        switch stage {
        case 0: return Color(red: 0.28, green: 0.48, blue: 1.0)
        case 1: return Color(red: 0.35, green: 0.72, blue: 1.0)
        case 2: return Color(red: 0.62, green: 0.48, blue: 1.0)
        case 3: return Color(red: 1.0, green: 0.58, blue: 0.22)
        case 4: return Color.white.opacity(0.55)
        default: return Color.white.opacity(0.15)
        }
    }
}
#endif
