#if DEBUG
import SwiftUI

/// Temporary DEBUG-only watch capability screen. Not compiled into Release.
struct WatchDiagnosticsView: View {
    @ObservedObject private var diagnostics = WatchCapabilityDiagnostics.shared
    @ObservedObject private var sleepDiagnostics = WatchSleepDiagnostics.shared
    @Environment(\.dismiss) private var dismiss
    @State private var toast: String?
    @State private var sdkReport = SDKRuntimeDiagnostics.probe()

    var body: some View {
        ZStack {
            ProfileSetupBackground()

            VStack(spacing: 0) {
                topBar
                    .padding(.horizontal, ProfileTheme.contentInset)
                    .padding(.top, 6)

                ScrollView(showsIndicators: false) {
                    VStack(alignment: .leading, spacing: 14) {
                        Text("Только DEBUG. Чтение сна с часов запускается отдельной кнопкой и только в DebugObjC. При подключении оно не стартует.")
                            .font(AppFont.interBold(12))
                            .foregroundStyle(ProfileTheme.muted)
                            .fixedSize(horizontal: false, vertical: true)

                        actionRow

                        sectionTitle("Параметры устройства")
                        paramsCard

                        sectionTitle("Статус функций")
                        statusCard

                        sectionTitle("Автоматический мониторинг")
                        autoMonitCard

                        sectionTitle("Диагностика SDK")
                        sdkDiagnosticsCard

                        sectionTitle("Диагностика сна")
                        sleepDiagnosticsCard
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
                        .background(Capsule().fill(Color(red: 0.05, green: 0.18, blue: 0.12).opacity(0.95)))
                        .padding(.bottom, 28)
                }
            }
        }
        .navigationBarHidden(true)
        .task {
            sdkReport = SDKRuntimeDiagnostics.probe()
            SDKRuntimeDiagnostics.log(sdkReport)
            if diagnostics.snapshot == nil {
                await diagnostics.refresh()
            }
        }
    }

    private var topBar: some View {
        HStack {
            Button { dismiss() } label: {
                Image(systemName: "chevron.left")
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 36, height: 36)
            }
            .buttonStyle(.plain)
            Spacer()
            Text("Диагностика часов")
                .font(AppFont.interBold(17))
                .foregroundStyle(.white)
            Spacer()
            Color.clear.frame(width: 36, height: 36)
        }
    }

    private var actionRow: some View {
        VStack(spacing: 10) {
            Button {
                Task { await diagnostics.refresh() }
            } label: {
                HStack {
                    if diagnostics.isRefreshing {
                        ProgressView().tint(.white)
                    }
                    Text("Обновить диагностику")
                        .font(AppFont.interBold(15))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Capsule().fill(ProfileTheme.accent))
            }
            .buttonStyle(.plain)
            .disabled(diagnostics.isRefreshing)

            Button {
                diagnostics.copyReportToPasteboard()
                flash(diagnostics.lastCopyMessage ?? "Отчёт скопирован")
            } label: {
                Text("Скопировать диагностический отчёт")
                    .font(AppFont.interBold(14))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(
                        Capsule()
                            .strokeBorder(ProfileTheme.cardBorder, lineWidth: 1)
                            .background(Capsule().fill(ProfileTheme.cardFill))
                    )
            }
            .buttonStyle(.plain)
        }
    }

    private var paramsCard: some View {
        let snap = diagnostics.snapshot
        return VStack(spacing: 0) {
            row("Модель", snap?.modelName ?? "—")
            divider
            row("deviceVersion", snap?.deviceVersion ?? "—")
            divider
            row("CPUType", valueWithLabel(snap?.cpuTypeRaw, snap?.cpuTypeLabel))
            divider
            row("sleepType", snap?.sleepTypeRaw ?? "—")
            divider
            row("stressType", snap?.stressTypeRaw ?? "—")
            divider
            row("hrvType", snap?.hrvTypeRaw ?? "—")
            divider
            row("hrvSupportAllDay", snap?.hrvSupportAllDayRaw ?? "—")
            divider
            row("healthGlanceType", valueWithLabel(snap?.healthGlanceTypeRaw, snap?.healthGlanceTypeLabel))
            divider
            row("saveDays", snap?.saveDaysRaw ?? "—")
        }
        .profileCard()
    }

    private var statusCard: some View {
        let snap = diagnostics.snapshot
        return VStack(spacing: 0) {
            row("Обычный сон", snap?.ordinarySleep.rawValue ?? WatchCapabilityDiagnostics.SupportStatus.unknown.rawValue)
            divider
            row("Точный сон", snap?.preciseSleep.rawValue ?? WatchCapabilityDiagnostics.SupportStatus.unknown.rawValue)
            divider
            row("Стресс", snap?.stress.rawValue ?? WatchCapabilityDiagnostics.SupportStatus.unknown.rawValue)
            divider
            row("HRV", snap?.hrv.rawValue ?? WatchCapabilityDiagnostics.SupportStatus.unknown.rawValue)
            divider
            row("Автоматический мониторинг", snap?.autoMonitoring.rawValue ?? WatchCapabilityDiagnostics.SupportStatus.unknown.rawValue)
        }
        .profileCard()
    }

    private var autoMonitCard: some View {
        let snap = diagnostics.snapshot
        return VStack(alignment: .leading, spacing: 10) {
            Text(snap?.autoMonitNote ?? "Нет данных")
                .font(AppFont.interBold(12))
                .foregroundStyle(ProfileTheme.muted)
                .fixedSize(horizontal: false, vertical: true)

            if let rows = snap?.autoMonitRows, !rows.isEmpty {
                ForEach(rows) { item in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("\(item.typeName) (raw \(item.typeRaw))")
                            .font(AppFont.interBold(14))
                            .foregroundStyle(.white)
                        Text("on=\(item.isOn ? "YES" : "NO")  interval=\(item.intervalMinutes) мин  \(item.startTime)–\(item.endTime)  range=\(item.supportsRangeTime ? "YES" : "NO")")
                            .font(AppFont.interBold(12))
                            .foregroundStyle(ProfileTheme.muted)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 4)
                }
            }
        }
        .padding(14)
        .profileCard()
    }

    private var sdkDiagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Проверка только наличия методов NSString(Time). Сами year/hour не вызываются. AllData и чтение сна не запускаются.")
                .font(AppFont.interBold(12))
                .foregroundStyle(ProfileTheme.muted)
                .fixedSize(horizontal: false, vertical: true)
            row("Конфигурация", sdkReport.buildConfiguration)
            row("Флаг TAMYRFLOW_OBJC", sdkReport.objcFlagCompiled ? "да" : "нет")
            row("Все методы на месте", sdkReport.allPresent ? "да" : "нет")
            ForEach(sdkReport.methods, id: \.selector) { method in
                row(
                    method.selector,
                    "responds=\(method.respondsToSelector ? "YES" : "NO")  classMethod=\(method.classGetInstanceMethod ? "YES" : "NO")"
                )
            }
        }
        .padding(14)
        .profileCard()
    }

    private var sleepDiagnosticsCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("«Прочитать сон с часов» доступно только в DebugObjC после проверки методов NSString(Time), авторизации часов и sleepType == 1. AllData после сна продолжает другие дампы; их обработчики остаются закрыты. HealthKit не используется.")
                .font(AppFont.interBold(12))
                .foregroundStyle(ProfileTheme.muted)
                .fixedSize(horizontal: false, vertical: true)

            if !sleepDiagnostics.readProgress.isEmpty {
                Text(sleepDiagnostics.readProgress)
                    .font(AppFont.interBold(12))
                    .foregroundStyle(.white)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Picker("Дата", selection: $sleepDiagnostics.selectedDate) {
                ForEach(sleepDiagnostics.availableDates, id: \.self) { date in
                    Text(Self.dayLabel(date)).tag(date)
                }
            }
            .pickerStyle(.menu)
            .tint(.white)

            Button {
                Task { await sleepDiagnostics.readSleepFromWatch() }
            } label: {
                HStack {
                    if sleepDiagnostics.isReading {
                        ProgressView().tint(.white)
                    }
                    Text("Прочитать сон с часов")
                        .font(AppFont.interBold(15))
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity)
                .frame(height: 48)
                .background(Capsule().fill(ProfileTheme.accent))
            }
            .buttonStyle(.plain)
            .disabled(sleepDiagnostics.isReading)

            Button {
                Task { await sleepDiagnostics.readSelectedDay() }
            } label: {
                Text("Получить данные сна")
                    .font(AppFont.interBold(14))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(
                        Capsule()
                            .strokeBorder(ProfileTheme.cardBorder, lineWidth: 1)
                            .background(Capsule().fill(ProfileTheme.cardFill))
                    )
            }
            .buttonStyle(.plain)
            .disabled(sleepDiagnostics.isReading)

            Button {
                sleepDiagnostics.copyReportToPasteboard()
                flash("Отчёт сна скопирован")
            } label: {
                Text("Скопировать отчёт сна")
                    .font(AppFont.interBold(14))
                    .foregroundStyle(.white)
                    .frame(maxWidth: .infinity)
                    .frame(height: 44)
                    .background(
                        Capsule()
                            .strokeBorder(ProfileTheme.cardBorder, lineWidth: 1)
                            .background(Capsule().fill(ProfileTheme.cardFill))
                    )
            }
            .buttonStyle(.plain)
            .disabled(sleepDiagnostics.report == nil)

            if let report = sleepDiagnostics.report {
                row("Статус", report.outcome.rawValue)
                row("Дата", report.selectedDate)
                row("Сегментов", "\(report.segmentCount)")
                row("Источник", report.source)
                Text(report.detail)
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)

                ForEach(report.segments) { segment in
                    VStack(alignment: .leading, spacing: 4) {
                        row("Засыпание", segment.fallAsleep)
                        row("Пробуждение", segment.wake)
                        row("Всего, мин", segment.totalMinutes)
                        row("Глубокий, мин", segment.deepMinutes)
                        row("Лёгкий, мин", segment.lightMinutes)
                        row("REM, мин", segment.remMinutes)
                        row("Бодрствование, мин", segment.awakeMinutes)
                        row("Пробуждения", segment.awakeCount)
                        row("Поминутная кривая", segment.hasMinuteCurve ? "есть" : "нет")
                        if segment.hasMinuteCurve {
                            Text(segment.minuteCurve)
                                .font(AppFont.interBold(11))
                                .foregroundStyle(ProfileTheme.muted)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                }
            }
        }
        .padding(14)
        .profileCard()
    }

    private static func dayLabel(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: date)
    }

    private func sectionTitle(_ text: String) -> some View {
        Text(text)
            .font(AppFont.interBold(13))
            .foregroundStyle(ProfileTheme.muted)
            .padding(.top, 4)
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Text(title)
                .font(AppFont.interBold(13))
                .foregroundStyle(ProfileTheme.muted)
            Spacer(minLength: 8)
            Text(value)
                .font(AppFont.interBold(13))
                .foregroundStyle(.white)
                .multilineTextAlignment(.trailing)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
    }

    private var divider: some View {
        Rectangle().fill(ProfileTheme.rowDivider).frame(height: 0.5).padding(.leading, 16)
    }

    private func valueWithLabel(_ raw: String?, _ label: String?) -> String {
        let r = raw ?? "—"
        guard let label, !label.isEmpty else { return r }
        return "\(r) · \(label)"
    }

    private func flash(_ text: String) {
        withAnimation { toast = text }
        Task {
            try? await Task.sleep(nanoseconds: 1_600_000_000)
            withAnimation { toast = nil }
        }
    }
}
#endif
