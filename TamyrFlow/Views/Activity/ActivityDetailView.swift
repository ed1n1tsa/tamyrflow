#if TAMYRFLOW_BETA
import SwiftUI

struct ActivityDetailView: View {
    @ObservedObject var service: ActivityService
    let entryID: UUID
    @EnvironmentObject private var language: LanguageStore

    private var entry: ActivityEntry? { service.entries.first { $0.id == entryID } }

    var body: some View {
        let _ = language.revision
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                AppHeaderBackButton()
                Text(entry?.title ?? L10n.Activity.screenTitle)
                    .font(AppFont.interBold(20))
                    .foregroundStyle(.white)
                    .accessibilityAddTraits(.isHeader)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, ProfileTheme.contentInset)
            .padding(.top, 6)

            ScrollView(showsIndicators: false) {
                if let entry {
                    VStack(alignment: .leading, spacing: 14) {
                        Image(entry.typeKey.assetName)
                            .resizable()
                            .scaledToFit()
                            .frame(width: 72, height: 72)
                            .accessibilityHidden(true)
                        row(L10n.Activity.duration, L10n.durationFormatter.string(entry.durationMin))
                        row(L10n.Activity.dateTime, PulseFormatters.shortDateTime(entry.startedAt))
                        row(L10n.Activity.intensity, L10n.Activity.intensityTitle(entry.intensity))
                        if !entry.notes.isEmpty {
                            row(L10n.Activity.notes, entry.notes)
                        }
                    }
                    .padding(16)
                    .profileCard()
                    .padding(.horizontal, ProfileTheme.contentInset)
                    .padding(.top, 16)
                    .padding(.bottom, 28)
                } else {
                    Text(L10n.Pulse.noData)
                        .font(AppFont.interBold(15))
                        .foregroundStyle(ProfileTheme.muted)
                        .padding(.top, 40)
                }
            }
        }
        .background { GoalsBackgroundView() }
    }

    private func row(_ title: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(AppFont.interBold(12))
                .foregroundStyle(ProfileTheme.muted)
            Text(value)
                .font(AppFont.interBold(16))
                .foregroundStyle(.white)
                .fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityElement(children: .combine)
    }
}
#endif
