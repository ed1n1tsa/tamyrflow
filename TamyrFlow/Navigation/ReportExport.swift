#if TAMYRFLOW_BETA
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// Builds a diagnostic report only when the user shares it.
struct ReportExport: Transferable {
    enum Kind: Sendable { case sleep, bluetooth }

    let kind: Kind
    let ble: BleService

    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation { export in
            await export.text()
        }
    }

    @MainActor
    private func text() -> String {
        switch kind {
        case .sleep: return BetaSleepSyncService.shared.shareReportText()
        case .bluetooth: return ble.bluetoothLinkReport()
        }
    }
}
#endif
