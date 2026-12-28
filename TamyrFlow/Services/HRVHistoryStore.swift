#if TAMYRFLOW_BETA
import Auth
import Combine
import Foundation
import VeepooBleSDK

/// HRV history of the signed-in account and its watch. Lives only on this phone.
/// Takes what AllData has already stored in the SDK database and sends nothing to the watch.
@MainActor
final class HRVHistoryStore: ObservableObject {
    static let shared = HRVHistoryStore()

    /// Oldest first.
    @Published private(set) var samples: [HRVSample] = []

    enum Import: String {
        case notRun = "not_run"
        case ok
        case empty
        case noDevice = "no_device"
        case readFailed = "read_failed"
        case saveFailed = "save_failed"
    }

    private(set) var lastImport = Import.notRun
    private var added = 0
    private let files: HRVHistoryFiles
    private weak var ble: BleService?
    private weak var auth: AuthService?
    private var observers: [AnyCancellable] = []
    private var loadedKey = ""

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        files = HRVHistoryFiles(root: base.appendingPathComponent("HRVHistory", isDirectory: true))
    }

    var latest: HRVSample? { samples.last }

    private var account: String? { auth?.session?.user.id.uuidString }
    var accountID: String? { account }

    func attach(ble: BleService, auth: AuthService) {
        self.ble = ble
        self.auth = auth
        observers = [
            auth.$session.map { $0?.user.id }.removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.reload() },
            ble.$connectionStatus.removeDuplicates()
                .receive(on: DispatchQueue.main)
                .sink { [weak self] _ in self?.reload() },
        ]
        reload()
    }

    /// Shows the saved history of the current account and watch.
    func reload() {
        guard let account else {
            show([], key: "")
            return
        }
        let deviceKey: String
        if let device = ble?.pairedDeviceAddress(of: account) {
            deviceKey = HRVHistoryFiles.name(device)
        } else if let last = files.lastDevice(account: account) {
            deviceKey = last
        } else {
            show([], key: "")
            return
        }
        let key = account + "." + deviceKey
        guard key != loadedKey else { return }
        show(files.load(account: account, deviceKey: deviceKey), key: key)
    }

    /// Called after AllData has finished. A failure leaves the saved history as it is.
    @discardableResult
    func importStoredRecords(now: Date = Date()) -> Import {
        reload()
        added = 0
        lastImport = performImport(now: now)
        return lastImport
    }

    private func performImport(now: Date) -> Import {
        guard let account, let ble, ble.isSDKConfigured, let device = ble.pairedDeviceAddress(of: account) else { return .noDevice }
        let model = ble.connectedDevice
        if let connected = model?.deviceAddress?.trimmingCharacters(in: .whitespacesAndNewlines), !connected.isEmpty, connected != device {
            return .noDevice
        }
        let calendar = HRVDiagnosticsLogic.calendar()
        guard let summary = HRVDiagnosticsService.readHRV(tableID: device, saveDays: model.map { Int($0.saveDays) }, now: now, calendar: calendar) else {
            return .readFailed
        }
        let incoming = HRVHistoryLogic.samples(from: summary, calendar: calendar)
        guard !incoming.isEmpty else { return .empty }
        let merged = HRVHistoryLogic.merge(samples, incoming, now: now)
        files.rememberDevice(device, account: account)
        guard merged != samples else { return .ok }
        guard files.save(merged, account: account, device: device) else { return .saveFailed }
        added = max(0, merged.count - samples.count)
        samples = merged
        return .ok
    }

    func remove(account: String) {
        files.remove(account: account)
        show([], key: "")
    }

    private func show(_ next: [HRVSample], key: String) {
        if key != loadedKey {
            lastImport = .notRun
            added = 0
        }
        loadedKey = key
        if samples != next { samples = next }
    }

    /// Counts only.
    func reportLine() -> String {
        let days = Set(samples.map { String($0.clock.prefix(10)) }).count
        return "hrvHistory import=\(lastImport.rawValue) added=\(added) stored=\(samples.count) days=\(days)"
    }
}
#endif
