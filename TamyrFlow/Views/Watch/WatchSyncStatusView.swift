#if TAMYRFLOW_BETA
import SwiftUI

/// Progress while the watch is read, otherwise the time of the last complete read.
struct WatchSyncStatusView: View {
    @ObservedObject private var sync = WatchFullSyncService.shared
    var showsPrefix = true
    let font: Font
    let color: Color

    #if TAMYRFLOW_BETA
    @Environment(\.locale) private var appLocale
    #endif

    var body: some View {
        #if TAMYRFLOW_BETA
        let _ = appLocale
        #endif
        HStack(spacing: 6) {
            if sync.isRunning {
                ProgressView().controlSize(.mini).tint(color)
            } else if showsPrefix {
                Image(systemName: sync.outcome == .partial ? "exclamationmark.arrow.triangle.2.circlepath" : "arrow.triangle.2.circlepath")
            }
            Text(text)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .font(font)
        .foregroundStyle(color)
        .animation(.easeInOut(duration: 0.2), value: sync.isRunning)
        .accessibilityElement(children: .combine)
    }

    private var text: String {
        if sync.isRunning { return L10n.Home.syncRunning }
        let last = sync.lastCompleteAt.map(PulseFormatters.relativeDateTime) ?? "—"
        switch sync.outcome {
        case .partial: return String(format: L10n.Home.syncPartialFormat, last)
        case .timeout, .failed: return String(format: L10n.Home.syncFailedFormat, last)
        case .complete, nil: return showsPrefix ? "\(L10n.Home.syncPrefix): \(last)" : last
        }
    }
}
#endif
