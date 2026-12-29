#if DEBUG || TAMYRFLOW_BETA
import SwiftUI
import UIKit

enum SleepStyle {
    static let moon = Color(red: 0.62, green: 0.72, blue: 1.0)
    static let sun = Color(red: 1.0, green: 0.78, blue: 0.36)
    static let inset = Color.white.opacity(0.05)

    static func color(_ stage: SleepStage) -> Color {
        switch stage {
        case .awake: return Color(red: 1.0, green: 0.55, blue: 0.27)
        case .insomnia: return Color(red: 0.98, green: 0.74, blue: 0.36)
        case .rem: return Color(red: 0.20, green: 0.84, blue: 0.80)
        case .light: return Color(red: 0.33, green: 0.68, blue: 1.0)
        case .deep: return Color(red: 0.42, green: 0.36, blue: 1.0)
        }
    }

    /// Width of a line in the app font at the current text size.
    static func textWidth(_ text: String, size: CGFloat) -> CGFloat {
        let font = UIFont(name: "Inter-Bold", size: size) ?? .systemFont(ofSize: size, weight: .heavy)
        return ceil((text as NSString).size(withAttributes: [.font: font]).width)
    }
}

enum SleepFormat {
    static func duration(_ minutes: Int) -> String { L10n.durationFormatter.string(minutes) }

    static func clock(_ date: Date) -> String {
        let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    static func fullDate(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = PulseFormatters.locale
        formatter.dateStyle = .long
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }

    static func dayMonth(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = PulseFormatters.locale
        formatter.setLocalizedDateFormatFromTemplate("dMMMM")
        return formatter.string(from: date)
    }

    static func updated(_ date: Date?, calendar: Calendar = .current) -> String {
        guard let date else { return L10n.SleepScreen.neverUpdated }
        let time = clock(date)
        if calendar.isDateInToday(date) { return String(format: L10n.SleepScreen.updatedToday, time) }
        if calendar.isDateInYesterday(date) { return String(format: L10n.SleepScreen.updatedYesterday, time) }
        return String(format: L10n.SleepScreen.updatedOn, dayMonth(date), time)
    }
}

extension View {
    func sleepCard(padding: CGFloat = 16) -> some View {
        self
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(Color(red: 6 / 255, green: 18 / 255, blue: 40 / 255).opacity(0.78))
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .strokeBorder(
                                LinearGradient(
                                    colors: [ProfileTheme.cardBorder.opacity(0.95), ProfileTheme.cardBorder.opacity(0.35)],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                lineWidth: 1
                            )
                    )
            )
    }
}

struct SleepRoundButton: View {
    let systemImage: String
    let label: String
    var isEnabled = true
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: systemImage)
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(isEnabled ? .white : ProfileTheme.muted.opacity(0.4))
                .frame(width: 40, height: 40)
                .background(
                    Circle()
                        .fill(ProfileTheme.cardFill)
                        .overlay(Circle().strokeBorder(ProfileTheme.cardBorder, lineWidth: 1))
                )
                .contentShape(Circle())
                #if TAMYRFLOW_BETA
                .tapTarget()
                #endif
        }
        .buttonStyle(.plain)
        .disabled(!isEnabled)
        .accessibilityLabel(label)
    }
}
#endif
