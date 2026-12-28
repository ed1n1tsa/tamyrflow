#if TAMYRFLOW_BETA
import Charts
import SwiftUI

/// Interactive HRV chart. Only real measurements or daily averages are drawn.
struct HRVChartView: View {
    let points: [HRVHistoryLogic.Point]
    let window: HRVHistoryLogic.Window
    let period: PulsePeriod
    @Binding var selected: HRVHistoryLogic.Point?
    @Environment(\.locale) private var appLocale

    var body: some View {
        let _ = appLocale
        VStack(alignment: .leading, spacing: 10) {
            if points.isEmpty {
                VStack(spacing: 10) {
                    HRVIcon(size: 44).opacity(0.7)
                    Text(L10n.Pulse.noData)
                        .font(AppFont.interBold(15))
                        .foregroundStyle(.white)
                    Text(L10n.HRV.emptyPeriod)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .multilineTextAlignment(.center)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 200)
            } else {
                chart.frame(height: 200)
                selection
            }
        }
    }

    private var chart: some View {
        Chart {
            ForEach(points) { point in
                LineMark(x: .value("t", point.date), y: .value("v", point.value), series: .value("s", point.segment))
                    .foregroundStyle(HRVStyle.accent)
                    .interpolationMethod(.linear)
                    .lineStyle(StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
                PointMark(x: .value("t", point.date), y: .value("v", point.value))
                    .symbolSize(selected?.id == point.id ? 70 : (period == .day ? 12 : 28))
                    .foregroundStyle(selected?.id == point.id ? Color.white : HRVStyle.accent)
            }
            if let selected {
                RuleMark(x: .value("sel", selected.date))
                    .foregroundStyle(Color.white.opacity(0.3))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
            }
        }
        .chartXScale(domain: xDomain)
        .chartYScale(domain: yDomain)
        .chartXAxis {
            AxisMarks(values: ticks) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.white.opacity(0.08))
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        Text(label(date))
                            .font(.caption2)
                            .foregroundStyle(ProfileTheme.muted)
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(Color.white.opacity(0.10))
                AxisValueLabel {
                    if let number = value.as(Double.self) {
                        Text("\(Int(number))")
                            .font(.caption2)
                            .foregroundStyle(ProfileTheme.muted)
                    }
                }
            }
        }
        .chartOverlay { proxy in
            GeometryReader { geo in
                ChartScrubOverlay { location in
                    guard let plot = proxy.plotFrame else { return }
                    guard let date: Date = proxy.value(atX: location - geo[plot].origin.x) else { return }
                    selected = points.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) }
                }
            }
        }
    }

    @ViewBuilder
    private var selection: some View {
        if let selected {
            HStack(spacing: 8) {
                Circle().fill(HRVStyle.accent).frame(width: 7, height: 7)
                Text(HRVStyle.value(selected.value))
                    .font(AppFont.interBold(13))
                    .foregroundStyle(.white)
                Text(selectionDetail(selected))
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.black.opacity(0.25)))
            .accessibilityElement(children: .combine)
        } else {
            Text(period == .day ? L10n.HRV.chartHint : L10n.HRV.dailyHint)
                .font(AppFont.interBold(11))
                .foregroundStyle(ProfileTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func selectionDetail(_ point: HRVHistoryLogic.Point) -> String {
        guard let count = point.count else { return PulseFormatters.shortDateTime(point.date) }
        return String(format: L10n.HRV.dayAverageFormat, HRVStyle.day(point.date), count)
    }

    private var xDomain: ClosedRange<Date> {
        if period == .day { return window.start...window.end }
        let last = Calendar.current.date(byAdding: .day, value: -1, to: window.end) ?? window.end
        return window.start.addingTimeInterval(-12 * 3600)...last.addingTimeInterval(12 * 3600)
    }

    private var yDomain: ClosedRange<Double> {
        let values = points.map(\.value)
        let low = values.min() ?? 0
        let high = values.max() ?? 100
        let pad = max((high - low) * 0.15, 5)
        return max(0, (low - pad).rounded(.down))...(high + pad).rounded(.up)
    }

    private var ticks: [Date] {
        let calendar = Calendar.current
        switch period {
        case .day:
            return stride(from: 0, through: 24, by: 6).compactMap { hour in
                hour == 24 ? window.end : calendar.date(bySettingHour: hour, minute: 0, second: 0, of: window.start)
            }
        case .week:
            return (0..<window.days).compactMap { calendar.date(byAdding: .day, value: $0, to: window.start) }
        case .month:
            return stride(from: 1, to: window.days, by: 7).compactMap { calendar.date(byAdding: .day, value: $0, to: window.start) }
        }
    }

    private func label(_ date: Date) -> String {
        switch period {
        case .day: return date >= window.end ? "24:00" : HRVStyle.clock(date)
        case .week: return PulseFormatters.weekdayShort(date)
        case .month: return HRVStyle.day(date)
        }
    }
}
#endif
