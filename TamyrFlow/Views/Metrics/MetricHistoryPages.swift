#if TAMYRFLOW_BETA
import SwiftUI

struct MetricHistoryRow: Identifiable, Equatable {
    var id: String
    var date: Date
    var valueText: String
}

struct MetricHistoryScreen: View {
    let title: String
    let rows: [MetricHistoryRow]
    let isLoading: Bool
    let canLoadMore: Bool
    let onLoadMore: () -> Void

    @Environment(\.appRouter) private var router
    private var calendar: Calendar { .current }

    var body: some View {
        ZStack {
            MetricDetailStyle.background
            VStack(spacing: 0) {
                header
                if isLoading && rows.isEmpty {
                    Spacer()
                    ProgressView().tint(.white)
                    Spacer()
                } else if rows.isEmpty {
                    Spacer()
                    Text(L10n.MetricDetail.noMeasurements)
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(MetricDetailStyle.secondaryText)
                    Spacer()
                } else {
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                            ForEach(MetricDetailLogic.historyDays(rows.map(\.date), calendar: calendar), id: \.self) { day in
                                Section {
                                    ForEach(rows.filter { calendar.isDate($0.date, inSameDayAs: day) }) { row in
                                        historyLine(row)
                                            .onAppear {
                                                if row.id == rows.last?.id, canLoadMore { onLoadMore() }
                                            }
                                    }
                                } header: {
                                    Text(MetricDetailFormat.historyDay(day))
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundStyle(MetricDetailStyle.secondaryText)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .padding(.top, 16)
                                        .padding(.bottom, 6)
                                        .background(MetricDetailStyle.backgroundBottom)
                                }
                            }
                            if canLoadMore {
                                ProgressView().tint(.white).padding()
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.bottom, 28)
                    }
                }
            }
        }
        .navigationBarHidden(true)
    }

    private var header: some View {
        ZStack {
            Text(title)
                .font(.system(size: 20, weight: .semibold))
                .foregroundStyle(.white)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 52)
            HStack {
                Button { router?.pop() } label: {
                    Image(systemName: "chevron.left")
                        .font(.system(size: 20, weight: .semibold))
                        .foregroundStyle(.white)
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(L10n.Nav.back)
                Spacer()
            }
        }
        .padding(.horizontal, 8)
        .frame(minHeight: 50)
    }

    private func historyLine(_ row: MetricHistoryRow) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(MetricDetailFormat.clock(row.date))
                    .font(.system(size: 16))
                    .foregroundStyle(MetricDetailStyle.secondaryText)
                Spacer()
                Text(row.valueText)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(.white)
                    .monospacedDigit()
            }
            .frame(minHeight: 42)
            Rectangle().fill(MetricDetailStyle.divider).frame(height: 0.5)
        }
    }
}

struct MetricPulseHistoryPage: View {
    @ObservedObject var service: PulseService
    @State private var items: [PulseMeasurement] = []
    @State private var isLoading = false
    @State private var canLoadMore = true
    @State private var hasLoaded = false

    var body: some View {
        MetricHistoryScreen(
            title: L10n.MetricDetail.historyTitle,
            rows: items.map {
                MetricHistoryRow(
                    id: $0.id.uuidString,
                    date: $0.recordedAt,
                    valueText: "\(MetricDetailFormat.number($0.value, kind: .pulse)) \(MetricDetailFormat.unit(.pulse))"
                )
            },
            isLoading: isLoading,
            canLoadMore: canLoadMore,
            onLoadMore: { Task { await loadMore() } }
        )
        .task {
            guard !hasLoaded else { return }
            await loadMore()
            hasLoaded = true
        }
    }

    private func loadMore() async {
        guard canLoadMore, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let page = await service.loadHistory(limit: 40, offset: items.count)
        if page.count < 40 { canLoadMore = false }
        let existing = Set(items.map(\.id))
        items.append(contentsOf: page.filter { !existing.contains($0.id) })
    }
}

struct MetricVitalHistoryPage: View {
    @ObservedObject var service: VitalMetricService
    @State private var items: [VitalMeasurement] = []
    @State private var isLoading = false
    @State private var canLoadMore = true
    @State private var hasLoaded = false

    private var kind: MetricDetailKind {
        switch service.kind {
        case .spo2: return .spo2
        case .temperature: return .temperature
        case .bloodPressure: return .bloodPressure
        case .steps: return .steps
        default: return .pulse
        }
    }

    var body: some View {
        MetricHistoryScreen(
            title: L10n.MetricDetail.historyTitle,
            rows: items.map { item in
                MetricHistoryRow(id: item.id.uuidString, date: item.recordedAt, valueText: valueText(item))
            },
            isLoading: isLoading,
            canLoadMore: canLoadMore,
            onLoadMore: { Task { await loadMore() } }
        )
        .task {
            guard !hasLoaded else { return }
            await loadMore()
            hasLoaded = true
        }
    }

    private func valueText(_ item: VitalMeasurement) -> String {
        let sample = MetricSample(id: item.id.uuidString, date: item.recordedAt, value: item.value, secondary: item.valueSecondary)
        if kind == .bloodPressure { return MetricDetailFormat.pair(sample) }
        if kind == .spo2 { return "\(MetricDetailFormat.number(item.value, kind: .spo2))%" }
        return MetricDetailFormat.valueWithUnit(sample, kind: kind)
    }

    private func loadMore() async {
        guard canLoadMore, !isLoading else { return }
        isLoading = true
        defer { isLoading = false }
        let page = await service.loadHistory(limit: 40, offset: items.count)
        if page.count < 40 { canLoadMore = false }
        let existing = Set(items.map(\.id))
        items.append(contentsOf: page.filter { !existing.contains($0.id) })
    }
}

struct MetricHRVHistoryPage: View {
    @ObservedObject private var store = HRVHistoryStore.shared

    var body: some View {
        MetricHistoryScreen(
            title: L10n.MetricDetail.historyTitle,
            rows: store.samples.sorted { $0.recordedAt > $1.recordedAt }.map {
                MetricHistoryRow(
                    id: $0.clock,
                    date: $0.recordedAt,
                    valueText: "\(MetricDetailFormat.number($0.value, kind: .hrv)) \(MetricDetailFormat.unit(.hrv))"
                )
            },
            isLoading: false,
            canLoadMore: false,
            onLoadMore: {}
        )
        .onAppear { store.reload() }
    }
}
#endif
