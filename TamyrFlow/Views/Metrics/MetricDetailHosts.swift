#if TAMYRFLOW_BETA
import SwiftUI

struct MetricPulseDetailPage: View {
    @ObservedObject var service: PulseService
    @Environment(\.appRouter) private var router
    @EnvironmentObject private var language: LanguageStore
    @State private var collapsed = false
    @State private var confirmLeave = false
    @State private var sheet: PulseSheetKind?
    @State private var afterSheet: AppRoute?
    @State private var toast: String?

    var body: some View {
        let _ = language.revision
        ZStack {
            MetricDetailScreen(
                kind: .pulse,
                title: L10n.Pulse.title,
                period: periodBinding,
                rangeEnd: rangeBinding,
                samples: service.measurements.map {
                    MetricSample(id: $0.id.uuidString, date: $0.recordedAt, value: $0.value, secondary: nil)
                },
                isLoading: service.isLoading,
                errorText: service.lastError,
                watchConnected: service.isWatchConnected,
                showsMeasure: true,
                measureTitle: L10n.Pulse.measureNow,
                measureIcon: "waveform.path.ecg",
                onMeasure: { Task { await service.measureHeartNow() } },
                onConnect: { sheet = .howItWorks },
                onHistory: { router?.push(.pulseHistory) },
                onPeriodChange: { next in Task { await changePeriod(next) } },
                onDateChange: { date in Task { await changeDate(date) } },
                extra: AnyView(about)
            )
            overlay
            toastBanner
        }
        .task { await service.refreshIfStale() }
        .refreshable { await service.refresh() }
        .refreshOnReturn { Task { await service.refreshIfStale() } }
        .onChange(of: service.syncState) { _, state in
            if state != .loading { collapsed = false; confirmLeave = false }
            handle(state)
        }
        .leaveGuard(.pulse, isActive: service.isMeasuring) { confirmLeave = true }
        .measurementLeaveConfirmation(isPresented: $confirmLeave) {
            service.cancelMeasurement()
            router?.popWithoutAsking()
        }
        .sheet(item: $sheet, onDismiss: {
            if let route = afterSheet {
                afterSheet = nil
                router?.push(route)
            }
        }) { kind in
            PulseInfoSheet(
                kind: kind,
                onConnectWatch: { afterSheet = .myWatch },
                onRetry: { Task { await service.syncAvailableSources() } },
                onSupport: { afterSheet = .support },
                onDismiss: { sheet = nil }
            )
        }
        .autoHide($toast)
    }

    private var periodBinding: Binding<PulsePeriod> {
        Binding(get: { service.period }, set: { _ in })
    }

    private var rangeBinding: Binding<Date> {
        Binding(get: { service.rangeEnd }, set: { _ in })
    }

    private var about: some View {
        Button { sheet = .aboutPulse } label: {
            Text(L10n.Pulse.disclaimer)
                .font(.system(size: 13))
                .foregroundStyle(MetricDetailStyle.tertiaryText)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var overlay: some View {
        if case .loading = service.syncState {
            if collapsed {
                VStack {
                    Spacer()
                    MeasurementStatusPill(title: service.overlayMode == .measure ? L10n.Pulse.measuringTitle : L10n.Pulse.syncingTitle) {
                        collapsed = false
                    }
                }
            } else {
                measureOverlay(
                    title: service.overlayMode == .measure ? L10n.Pulse.measuringTitle : L10n.Pulse.syncingTitle,
                    body: service.overlayMode == .measure ? L10n.Pulse.measuringBody : L10n.Pulse.syncingBody,
                    measuring: service.isMeasuring,
                    collapse: { collapsed = true },
                    cancel: { service.cancelMeasurement() }
                )
            }
        }
    }

    @ViewBuilder
    private var toastBanner: some View {
        if let toast {
            VStack {
                Spacer()
                Text(toast)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.white)
                    .padding(12)
                    .background(Capsule().fill(Color.black.opacity(0.55)))
                    .padding(.bottom, 24)
            }
        }
    }

    private func changePeriod(_ period: PulsePeriod) async {
        service.period = period
        await service.refresh()
    }

    private func changeDate(_ date: Date) async {
        service.rangeEnd = Calendar.current.startOfDay(for: date)
        await service.refresh()
    }

    private func handle(_ state: PulseSyncState) {
        switch state {
        case .success:
            toast = service.overlayMode == .measure ? L10n.Pulse.toastMeasureSuccess : L10n.Pulse.toastSuccess
        case .noNewData: sheet = .noNewData
        case .noSource: sheet = .howItWorks
        case .error(let message): sheet = .syncError(message)
        case .idle, .loading: break
        }
    }
}

struct MetricVitalDetailPage: View {
    @ObservedObject var service: VitalMetricService
    @EnvironmentObject private var goals: GoalsService
    @Environment(\.appRouter) private var router
    @EnvironmentObject private var language: LanguageStore
    @State private var collapsed = false
    @State private var confirmLeave = false
    @State private var connectPrompt = false
    @State private var afterPrompt: AppRoute?
    @State private var errorText: String?
    @State private var toast: String?
    @State private var info = false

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
        let _ = language.revision
        ZStack {
            MetricDetailScreen(
                kind: kind,
                title: screenTitle,
                period: Binding(get: { service.period }, set: { _ in }),
                rangeEnd: Binding(get: { service.rangeEnd }, set: { _ in }),
                samples: service.measurements.map {
                    MetricSample(id: $0.id.uuidString, date: $0.recordedAt, value: $0.value, secondary: $0.valueSecondary)
                },
                isLoading: service.isLoading,
                errorText: errorText ?? service.lastError,
                watchConnected: service.isWatchConnected,
                showsMeasure: service.kind != .steps,
                measureTitle: service.kind == .spo2 ? L10n.MetricDetail.measureSpo2 : L10n.Vital.measureNow(for: service.kind),
                measureIcon: measureIcon,
                onMeasure: { Task { await service.measureNow() } },
                onConnect: { connectPrompt = true },
                onHistory: {
                    if let route = AppRoute.MetricRoute(rawValue: service.kind.rawValue) {
                        router?.push(.metricHistory(route))
                    }
                },
                onPeriodChange: { next in Task { await changePeriod(next) } },
                onDateChange: { date in Task { await changeDate(date) } },
                extra: AnyView(about),
                stepsGoal: goals.goals.first(where: { $0.category == .steps && $0.isActive })?.targetValue
            )
            overlay
        }
        .task {
            if service.kind == .steps { await goals.refreshIfStale() }
        }
        .task { await service.refreshIfStale() }
        .refreshable { await service.refresh() }
        .refreshOnReturn { Task { await service.refreshIfStale() } }
        .onChange(of: service.syncState) { _, state in
            if state != .loading { collapsed = false; confirmLeave = false }
            handle(state)
        }
        .leaveGuard(.metric(AppRoute.MetricRoute(rawValue: service.kind.rawValue) ?? .steps), isActive: service.isMeasuring) {
            confirmLeave = true
        }
        .measurementLeaveConfirmation(isPresented: $confirmLeave) {
            service.cancelMeasurement()
            router?.popWithoutAsking()
        }
        .sheet(isPresented: $connectPrompt, onDismiss: {
            if let route = afterPrompt {
                afterPrompt = nil
                router?.push(route)
            }
        }) {
            PulseInfoSheet(kind: .howItWorks, onConnectWatch: { afterPrompt = .myWatch }, onDismiss: { connectPrompt = false })
        }
        .sheet(isPresented: $info) { infoSheet }
        .autoHide($toast)
    }

    private var screenTitle: String {
        switch service.kind {
        case .spo2: return L10n.Indicators.title(for: .spo2)
        case .temperature: return L10n.Indicators.title(for: .temperature)
        case .bloodPressure: return L10n.Indicators.title(for: .bloodPressure)
        case .steps: return L10n.Indicators.title(for: .steps)
        default: return L10n.Indicators.title(for: service.kind)
        }
    }

    private var measureIcon: String {
        switch service.kind {
        case .spo2: return "drop"
        case .temperature: return "thermometer.medium"
        case .bloodPressure: return "gauge.with.dots.needle.33percent"
        default: return "waveform.path.ecg"
        }
    }

    private var about: some View {
        Button { info = true } label: {
            Text(L10n.Vital.disclaimer)
                .font(.system(size: 13))
                .foregroundStyle(MetricDetailStyle.tertiaryText)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
    }

    private var infoSheet: some View {
        VStack(spacing: 16) {
            Text(L10n.Vital.disclaimer)
                .font(.system(size: 15))
                .foregroundStyle(.white)
                .multilineTextAlignment(.center)
            Button(L10n.Pulse.gotIt) { info = false }
                .foregroundStyle(MetricDetailStyle.link)
        }
        .padding(24)
        .presentationDetents([.medium])
    }

    @ViewBuilder
    private var overlay: some View {
        if case .loading = service.syncState {
            if collapsed {
                VStack {
                    Spacer()
                    MeasurementStatusPill(title: service.overlayMode == .measure ? L10n.Vital.measuringTitle(for: service.kind) : L10n.Pulse.syncingTitle) {
                        collapsed = false
                    }
                }
            } else {
                measureOverlay(
                    title: service.overlayMode == .measure ? L10n.Vital.measuringTitle(for: service.kind) : L10n.Pulse.syncingTitle,
                    body: service.overlayMode == .measure ? L10n.Pulse.measuringBody : L10n.Pulse.syncingBody,
                    measuring: service.isMeasuring,
                    collapse: { collapsed = true },
                    cancel: { service.cancelMeasurement() }
                )
            }
        }
    }

    private func changePeriod(_ period: PulsePeriod) async {
        service.period = period
        await service.refresh()
    }

    private func changeDate(_ date: Date) async {
        service.rangeEnd = Calendar.current.startOfDay(for: date)
        await service.refresh()
    }

    private func handle(_ state: PulseSyncState) {
        switch state {
        case .success:
            toast = service.overlayMode == .measure ? L10n.Vital.toastMeasureSuccess : L10n.Pulse.toastSuccess
        case .error(let message):
            errorText = message == "unsupported" ? L10n.Err.tempUnsupported : message
        case .noSource:
            connectPrompt = true
        case .noNewData, .idle, .loading:
            break
        }
    }
}

struct MetricHRVDetailPage: View {
    @ObservedObject var store: HRVHistoryStore
    @Environment(\.appRouter) private var router
    @EnvironmentObject private var language: LanguageStore
    @State private var period: PulsePeriod = .day
    @State private var rangeEnd = Calendar.current.startOfDay(for: Date())

    var body: some View {
        let _ = language.revision
        MetricDetailScreen(
            kind: .hrv,
            title: L10n.HRV.title,
            period: $period,
            rangeEnd: $rangeEnd,
            samples: store.samples.map {
                MetricSample(id: $0.clock, date: $0.recordedAt, value: $0.value, secondary: nil)
            },
            isLoading: false,
            errorText: nil,
            watchConnected: true,
            showsMeasure: false,
            measureTitle: "",
            measureIcon: "",
            onMeasure: {},
            onConnect: {},
            onHistory: { router?.push(.hrvHistory) },
            onPeriodChange: { period = $0 },
            onDateChange: { rangeEnd = Calendar.current.startOfDay(for: $0) },
            extra: AnyView(hrvExtra)
        )
        .refreshable { await WatchFullSyncService.shared.sync(.pull) }
        .onAppear { store.reload() }
    }

    private var hrvExtra: some View {
        let window = MetricDetailLogic.window(period: period, endingOn: rangeEnd, calendar: .current)
        let stats = HRVHistoryLogic.stats(
            store.samples.filter { $0.recordedAt >= window.start && $0.recordedAt < window.endExclusive },
            calendar: .current
        )
        return VStack(alignment: .leading, spacing: 10) {
            hrvLine(L10n.HRV.count, stats.map { "\($0.count)" } ?? "—")
            hrvLine(L10n.HRV.dayAverage, stats?.dayAverage.map { HRVStyle.number($0) } ?? "—", note: "08:00–24:00")
            hrvLine(L10n.HRV.nightAverage, stats?.nightAverage.map { HRVStyle.number($0) } ?? "—", note: "00:00–08:00")
            Text(L10n.HRV.aboutTitle)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
                .padding(.top, 8)
            Text(L10n.HRV.aboutBody)
                .font(.system(size: 14))
                .foregroundStyle(MetricDetailStyle.secondaryText)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func hrvLine(_ title: String, _ value: String, note: String? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.system(size: 14))
                    .foregroundStyle(MetricDetailStyle.secondaryText)
                if let note {
                    Text(note)
                        .font(.system(size: 12))
                        .foregroundStyle(MetricDetailStyle.tertiaryText)
                }
            }
            Spacer()
            Text(value)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .monospacedDigit()
        }
    }
}

private func measureOverlay(title: String, body: String, measuring: Bool, collapse: @escaping () -> Void, cancel: @escaping () -> Void) -> some View {
    ZStack {
        Color.black.opacity(0.45).ignoresSafeArea()
        VStack(spacing: 14) {
            ProgressView().tint(.white)
            Text(title)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.white)
            Text(body)
                .font(.system(size: 13))
                .foregroundStyle(MetricDetailStyle.secondaryText)
                .multilineTextAlignment(.center)
            MeasurementOverlayActions(isMeasuring: measuring, collapse: collapse, cancel: cancel)
        }
        .padding(24)
        .background(RoundedRectangle(cornerRadius: 20, style: .continuous).fill(MetricDetailStyle.segmentBackground))
        .padding(.horizontal, 32)
    }
}
#endif
