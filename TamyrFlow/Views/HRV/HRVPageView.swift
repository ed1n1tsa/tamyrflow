#if TAMYRFLOW_BETA
import SwiftUI

/// HRV detail screen. Shows measurements the watch made by itself.
struct HRVPageView: View {
    @ObservedObject private var store = HRVHistoryStore.shared

    var body: some View {
        MetricHRVDetailPage(store: store)
    }
}
#endif
