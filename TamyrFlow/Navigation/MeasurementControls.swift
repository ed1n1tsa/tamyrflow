#if TAMYRFLOW_BETA
import SwiftUI

/// Buttons under the measurement overlay.
struct MeasurementOverlayActions: View {
    let isMeasuring: Bool
    let collapse: () -> Void
    let cancel: () -> Void

    var body: some View {
        VStack(spacing: 4) {
            Button(action: collapse) {
                Text(L10n.Nav.collapse)
                    .font(AppFont.interBold(14))
                    .foregroundStyle(ProfileTheme.accentSoft)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            if isMeasuring {
                Button(action: cancel) {
                    Text(L10n.Nav.cancelMeasurement)
                        .font(AppFont.interBold(14))
                        .foregroundStyle(AppTheme.danger)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

/// Visible status while the overlay is collapsed.
struct MeasurementStatusPill: View {
    let title: String
    let expand: () -> Void

    var body: some View {
        Button(action: expand) {
            HStack(spacing: 10) {
                ProgressView().controlSize(.small).tint(.white)
                Text(title)
                    .font(AppFont.interBold(13))
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.leading)
                Spacer(minLength: 0)
                Image(systemName: "chevron.up")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(ProfileTheme.muted)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(minHeight: 48)
            .background(
                Capsule(style: .continuous)
                    .fill(Color(red: 0.04, green: 0.1, blue: 0.2).opacity(0.97))
                    .overlay(Capsule(style: .continuous).strokeBorder(ProfileTheme.accent.opacity(0.7), lineWidth: 1))
            )
        }
        .buttonStyle(.plain)
        .padding(.horizontal, ProfileTheme.contentInset)
        .padding(.bottom, 12)
    }
}

extension View {
    func measurementLeaveConfirmation(isPresented: Binding<Bool>, stop: @escaping () -> Void) -> some View {
        confirmationDialog(L10n.Nav.leaveMeasurementTitle, isPresented: isPresented, titleVisibility: .visible) {
            Button(L10n.Nav.stopAndLeave, role: .destructive, action: stop)
            Button(L10n.Nav.keepMeasuring, role: .cancel) {}
        } message: {
            Text(L10n.Nav.leaveMeasurementBody)
        }
    }
}
#endif
