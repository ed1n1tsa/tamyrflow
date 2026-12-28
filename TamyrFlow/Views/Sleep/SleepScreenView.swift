#if DEBUG || TAMYRFLOW_BETA
import SwiftUI

/// The sleep screen without services, so it can be previewed with sample data.
struct SleepScreenView: View {
    let date: Date
    let sessions: [SleepSession]
    let lastSyncedAt: Date?
    let isSyncing: Bool
    let syncFailed: Bool
    let onBack: () -> Void
    let onSelectDate: (Date) -> Void
    let onRefresh: () -> Void

    @State private var showsCalendar = false
    @State private var calendarDate = Date()
    @State private var sessionID: String?
    @Environment(\.dynamicTypeSize) private var typeSize

    private var session: SleepSession? {
        sessions.first { $0.id == sessionID } ?? sessions.first
    }

    private var canGoForward: Bool {
        SleepPresentation.day(date, offset: 1) > SleepPresentation.day(date)
    }

    #if TAMYRFLOW_BETA
    @Environment(\.locale) private var appLocale
    #endif

    var body: some View {
        #if TAMYRFLOW_BETA
        let _ = appLocale
        #endif
        VStack(spacing: 0) {
            header
                .padding(.horizontal, ProfileTheme.contentInset)
                .padding(.top, 8)
                .padding(.bottom, 8)

            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 16) {
                    dateBar
                    syncStatus
                    if let session {
                        if sessions.count > 1 { sessionPicker(current: session) }
                        Group {
                            summaryCard(session)
                            chartCard(session)
                            stagesCard(session)
                        }
                        .id(session.id)
                        .transition(.opacity)
                    } else {
                        emptyCard
                            .transition(.opacity)
                    }
                }
                .padding(.horizontal, ProfileTheme.contentInset)
                .padding(.top, 4)
                .padding(.bottom, 28)
                .animation(.easeInOut(duration: 0.2), value: session?.id)
            }
            .refreshable { onRefresh() }
        }
        .background { HomeBackgroundView() }
        .toolbar(.hidden, for: .navigationBar)
        .sheet(isPresented: $showsCalendar) { calendarSheet }
    }

    // MARK: - Header

    private var header: some View {
        HStack(spacing: 12) {
            SleepRoundButton(systemImage: "chevron.left", label: L10n.SleepScreen.back, action: onBack)
            Text(L10n.SleepScreen.title)
                .font(AppFont.interBold(24))
                .foregroundStyle(.white)
                .accessibilityAddTraits(.isHeader)
            Spacer(minLength: 0)
        }
    }

    private var dateBar: some View {
        HStack(spacing: 8) {
            SleepRoundButton(systemImage: "chevron.left", label: L10n.SleepScreen.previousDay) {
                onSelectDate(SleepPresentation.day(date, offset: -1))
            }
            Button {
                calendarDate = date
                showsCalendar = true
            } label: {
                HStack(spacing: 8) {
                    Image(systemName: "calendar")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(ProfileTheme.accentSoft)
                    Text(SleepFormat.fullDate(date))
                        .font(AppFont.interBold(14))
                        .foregroundStyle(.white)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 8)
                .frame(maxWidth: .infinity, minHeight: 40)
                .background(
                    RoundedRectangle(cornerRadius: 20, style: .continuous)
                        .fill(ProfileTheme.cardFill)
                        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(ProfileTheme.cardBorder, lineWidth: 1))
                )
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint(L10n.SleepScreen.pickDate)
            SleepRoundButton(systemImage: "chevron.right", label: L10n.SleepScreen.nextDay, isEnabled: canGoForward) {
                onSelectDate(SleepPresentation.day(date, offset: 1))
            }
        }
    }

    private var calendarSheet: some View {
        NavigationStack {
            ScrollView {
                DatePicker(
                    L10n.SleepScreen.pickDate,
                    selection: $calendarDate,
                    in: ...Date(),
                    displayedComponents: .date
                )
                .datePickerStyle(.graphical)
                .labelsHidden()
                .tint(ProfileTheme.accent)
                .padding()
            }
            .navigationTitle(L10n.SleepScreen.pickDate)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L10n.SleepScreen.done) {
                        showsCalendar = false
                        onSelectDate(SleepPresentation.day(calendarDate))
                    }
                }
            }
        }
        .environment(\.locale, PulseFormatters.locale)
        .presentationDetents([.medium, .large])
        .preferredColorScheme(.dark)
    }

    // MARK: - Sync

    private var syncStatus: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(isSyncing ? L10n.SleepScreen.refreshing : SleepFormat.updated(lastSyncedAt))
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.muted)
                if syncFailed, !isSyncing {
                    Text(L10n.SleepScreen.refreshFailed)
                        .font(AppFont.interBold(11))
                        .foregroundStyle(SleepStyle.color(.awake))
                }
            }
            .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            Button(action: onRefresh) {
                ZStack {
                    if isSyncing {
                        ProgressView().controlSize(.small).tint(ProfileTheme.accentSoft)
                    } else {
                        Image(systemName: "arrow.triangle.2.circlepath")
                            .font(.system(size: 14, weight: .bold))
                            .foregroundStyle(ProfileTheme.accentSoft)
                    }
                }
                .frame(width: 36, height: 36)
                .background(Circle().fill(ProfileTheme.accent.opacity(0.16)))
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            #if TAMYRFLOW_BETA
            .tapTarget()
            #endif
            .disabled(isSyncing)
            .accessibilityLabel(L10n.SleepScreen.refresh)
        }
        .padding(.horizontal, 4)
        .animation(.easeInOut(duration: 0.2), value: isSyncing)
    }

    private func sessionPicker(current: SleepSession) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(L10n.SleepScreen.session)
                .font(AppFont.interBold(12))
                .foregroundStyle(ProfileTheme.muted)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(sessions) { item in
                        let isCurrent = item.id == current.id
                        Button {
                            sessionID = item.id
                        } label: {
                            Text(sessionTitle(item))
                                .font(AppFont.interBold(12))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(Capsule().fill(isCurrent ? ProfileTheme.accent : ProfileTheme.cardFill))
                                .overlay(Capsule().strokeBorder(ProfileTheme.cardBorder, lineWidth: 1))
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(isCurrent ? .isSelected : [])
                    }
                }
            }
        }
    }

    private func sessionTitle(_ item: SleepSession) -> String {
        if let start = item.start, let end = item.end {
            return "\(SleepFormat.clock(start)) – \(SleepFormat.clock(end))"
        }
        return item.totalMinutes.map { SleepFormat.duration($0) } ?? L10n.SleepScreen.noValue
    }

    // MARK: - Summary

    private func summaryCard(_ session: SleepSession) -> some View {
        let crossesMidnight = session.start.map { start in
            session.end.map { !Calendar.current.isDate(start, inSameDayAs: $0) } ?? false
        } ?? false
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 10))
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L10n.SleepScreen.duration)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(ProfileTheme.muted)
                Text(session.totalMinutes.map { SleepFormat.duration($0) } ?? L10n.SleepScreen.noValue)
                    .font(AppFont.interBold(36))
                    .foregroundStyle(.white)
                    .minimumScaleFactor(0.6)
                    .lineLimit(typeSize.isAccessibilitySize ? 2 : 1)
                    .contentTransition(.numericText())
            }
            layout {
                timeBlock(L10n.SleepScreen.fallAsleep, session.start, icon: "moon.fill", tint: SleepStyle.moon, showsDay: crossesMidnight)
                timeBlock(L10n.SleepScreen.wake, session.end, icon: "sun.max.fill", tint: SleepStyle.sun, showsDay: crossesMidnight)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .sleepCard()
    }

    private func timeBlock(_ title: String, _ time: Date?, icon: String, tint: Color, showsDay: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(tint)
                Text(title)
                    .font(AppFont.interBold(12))
                    .foregroundStyle(ProfileTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text(time.map { SleepFormat.clock($0) } ?? L10n.SleepScreen.noValue)
                .font(AppFont.interBold(time == nil ? 14 : 22))
                .foregroundStyle(.white)
                .monospacedDigit()
                .fixedSize(horizontal: false, vertical: true)
            if showsDay, let time {
                Text(SleepFormat.dayMonth(time))
                    .font(AppFont.interBold(11))
                    .foregroundStyle(ProfileTheme.muted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(SleepStyle.inset))
        .accessibilityElement(children: .combine)
    }

    // MARK: - Chart

    @ViewBuilder
    private func chartCard(_ session: SleepSession) -> some View {
        if let timeline = SleepTimeline(session) {
            VStack(alignment: .leading, spacing: 12) {
                cardTitle(L10n.SleepScreen.chart)
                SleepHypnogramView(timeline: timeline)
                    .dynamicTypeSize(...DynamicTypeSize.xxLarge)
            }
            .sleepCard()
        } else {
            let parts = SleepPresentation.shares(session).filter { $0.stage.isSleep && ($0.minutes ?? 0) > 0 }
            let total = parts.compactMap(\.minutes).reduce(0, +)
            if total > 0 {
                VStack(alignment: .leading, spacing: 12) {
                    cardTitle(L10n.SleepScreen.distribution)
                    GeometryReader { geo in
                        let usable = max(geo.size.width - CGFloat(parts.count - 1) * 3, 0)
                        HStack(spacing: 3) {
                            ForEach(parts) { part in
                                RoundedRectangle(cornerRadius: 5, style: .continuous)
                                    .fill(SleepStyle.color(part.stage))
                                    .frame(width: usable * CGFloat(part.minutes ?? 0) / CGFloat(total))
                            }
                        }
                    }
                    .frame(height: 18)
                    .accessibilityHidden(true)
                    Text(L10n.SleepScreen.distributionNote)
                        .font(AppFont.interBold(12))
                        .foregroundStyle(ProfileTheme.muted)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .sleepCard()
            }
        }
    }

    private func cardTitle(_ text: String) -> some View {
        Text(text)
            .font(AppFont.interBold(16))
            .foregroundStyle(.white)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }

    // MARK: - Stages

    private func stagesCard(_ session: SleepSession) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            cardTitle(L10n.SleepScreen.stages)
            ForEach(SleepPresentation.shares(session)) { share in
                stageRow(share)
            }
            Rectangle().fill(ProfileTheme.rowDivider).frame(height: 1)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    stageName(L10n.SleepScreen.awakenings, color: SleepStyle.color(.awake))
                    Spacer(minLength: 8)
                    valueText(session.awakenings.map { "\($0)" })
                }
                VStack(alignment: .leading, spacing: 4) {
                    stageName(L10n.SleepScreen.awakenings, color: SleepStyle.color(.awake))
                    valueText(session.awakenings.map { "\($0)" })
                }
            }
            .accessibilityElement(children: .combine)
        }
        .sleepCard()
    }

    private func stageRow(_ share: SleepStageShare) -> some View {
        let color = SleepStyle.color(share.stage)
        let name = stageName(L10n.SleepScreen.stage(share.stage), color: color)
        let value = valueText(share.minutes.map { minutes in
            let duration = SleepFormat.duration(minutes)
            return share.percent.map { "\(duration) · \($0)%" } ?? duration
        })
        return VStack(alignment: .leading, spacing: 8) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    name
                    Spacer(minLength: 8)
                    value
                }
                VStack(alignment: .leading, spacing: 4) {
                    name
                    value
                }
            }
            if share.minutes != nil {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.white.opacity(0.07))
                        Capsule()
                            .fill(color)
                            .frame(width: geo.size.width * CGFloat(share.fraction))
                    }
                }
                .frame(height: 6)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func stageName(_ text: String, color: Color) -> some View {
        HStack(spacing: 8) {
            Circle().fill(color).frame(width: 10, height: 10)
            Text(text)
                .font(AppFont.interBold(14))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func valueText(_ text: String?) -> some View {
        Text(text ?? L10n.SleepScreen.noValue)
            .font(AppFont.interBold(13))
            .foregroundStyle(text == nil ? ProfileTheme.muted : .white)
            .monospacedDigit()
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: - Empty

    private var emptyCard: some View {
        VStack(spacing: 12) {
            Image(systemName: "moon.zzz.fill")
                .font(.system(size: 34, weight: .semibold))
                .foregroundStyle(SleepStyle.moon)
                .frame(width: 80, height: 80)
                .background(Circle().fill(Color(red: 0.35, green: 0.45, blue: 0.95).opacity(0.22)))
                .padding(.bottom, 4)
                .accessibilityHidden(true)
            Text(L10n.SleepScreen.emptyTitle)
                .font(AppFont.interBold(18))
                .foregroundStyle(.white)
            Text(L10n.SleepScreen.emptyBody)
                .font(AppFont.interBold(13))
                .foregroundStyle(ProfileTheme.muted)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28)
        .sleepCard()
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG
private enum SleepPreviewData {
    static func time(_ day: Int, _ hour: Int, _ minute: Int) -> Date {
        Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute)) ?? Date()
    }

    static var night: SleepSession {
        let start = time(27, 23, 25)
        let plan: [(Int, Int)] = [(1, 40), (0, 120), (1, 90), (0, 110), (1, 80), (0, 80), (1, 90)]
        let stages: [Int?] = plan.flatMap { Array(repeating: $0.0, count: $0.1) }
        return SleepSession(
            id: "preview", start: start, end: time(28, 9, 35), totalMinutes: 610,
            deepMinutes: 310, lightMinutes: 300, remMinutes: 0, awakeMinutes: 0, awakenings: 0,
            spans: SleepPresentation.spans(stages: stages, start: start, pointSeconds: 60)
        )
    }

    static func screen(_ sessions: [SleepSession]) -> some View {
        SleepScreenView(
            date: time(28, 0, 0), sessions: sessions, lastSyncedAt: Date(), isSyncing: false, syncFailed: false,
            onBack: {}, onSelectDate: { _ in }, onRefresh: {}
        )
        .preferredColorScheme(.dark)
    }
}

#Preview("Sleep") { SleepPreviewData.screen([SleepPreviewData.night]) }
#Preview("Empty") { SleepPreviewData.screen([]) }
#endif
#endif
