#if TAMYRFLOW_BETA
import Auth
import Combine
import Foundation
import Network
import VeepooBleSDK

/// Local-first HRV history of the signed-in account and its watch.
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
    private var cloud: HRVCloudSync?
    private var retry: Task<Void, Never>?
    private var discovery: Task<Void, Never>?
    private var retrySeconds = 30
    private var schemaUnavailable = false
    private let network = NWPathMonitor()
    private var offline = false

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        files = HRVHistoryFiles(root: base.appendingPathComponent("HRVHistory", isDirectory: true))
        network.pathUpdateHandler = { [weak self] path in
            let connected = path.status == .satisfied
            Task { @MainActor [weak self] in
                guard let self else { return }
                let reconnected = self.offline && connected
                self.offline = !connected
                if reconnected && !self.schemaUnavailable {
                    self.retry?.cancel()
                    self.retry = nil
                    self.requestSync()
                }
            }
        }
        network.start(queue: .main)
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
            ble.$linkPhase.removeDuplicates()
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
        let device = ble?.pairedDeviceAddress(of: account)
        if let key = device.map({ HRVHistoryFiles.cloudKey(account: account, device: $0) }) ?? files.lastCloudDevice(account: account) {
            activate(HRVCloudScope(account: account, deviceKey: key), legacyDevice: device)
        } else if let legacy = files.lastDevice(account: account) {
            // Beta 21 kept only a digest. Show it offline; don't guess the remote key.
            let key = account + ".local." + legacy
            if key != loadedKey { show(files.load(account: account, deviceKey: legacy), key: key) }
        } else {
            guard loadedKey != account else { return }
            show([], key: account)
            requestSync()
        }
    }

    private func activate(_ scope: HRVCloudScope, legacyDevice: String?) {
        guard cloud?.scope != scope else { return }
        if let legacyDevice {
            _ = files.sdkImportStart(account: scope.account, device: legacyDevice, now: Date())
        }
        var saved = files.load(account: scope.account, deviceKey: scope.deviceKey)
        if saved.isEmpty, let legacyDevice {
            saved = files.load(account: scope.account, device: legacyDevice)
            if !saved.isEmpty {
                _ = files.saveCloudHistory(saved, account: scope.account, key: scope.deviceKey)
            }
        }
        show(saved, key: scope.account + "." + scope.deviceKey)
        cloud = HRVCloudSync(scope: scope)
        requestSync()
    }

    /// Called after AllData has finished. A failure leaves the saved history as it is.
    @discardableResult
    func importStoredRecords(now: Date = Date()) -> Import {
        reload()
        added = 0
        lastImport = performImport(now: now)
        if lastImport == .ok || lastImport == .empty { requestSync() }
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
        guard let start = files.sdkImportStart(account: account, device: device, now: now) else { return .readFailed }
        let incoming = HRVHistoryLogic.samples(from: summary, calendar: calendar).filter { $0.recordedAt >= start }
        guard !incoming.isEmpty else { return .empty }
        let merged = HRVHistoryLogic.merge(samples, incoming, now: now)
        guard merged != samples else { return .ok }
        guard let key = cloud?.scope.deviceKey,
              files.saveCloudHistory(merged, account: account, key: key) else { return .saveFailed }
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
            cloud = nil
            discovery?.cancel()
            discovery = nil
            retry?.cancel()
            retry = nil
            retrySeconds = 30
            schemaUnavailable = false
            lastImport = .notRun
            added = 0
        }
        loadedKey = key
        if samples != next { samples = next }
    }

    // MARK: - Independent cloud work. Never await it while holding the watch gate.

    private func isCurrent(_ session: HRVCloudSync) -> Bool {
        guard session === cloud, account == session.scope.account else { return false }
        guard let device = ble?.pairedDeviceAddress(of: session.scope.account) else { return true }
        return session.scope.deviceKey == HRVHistoryFiles.cloudKey(account: session.scope.account, device: device)
    }

    func requestSync() {
        guard let auth, let account, !offline, retry == nil else { return }
        let api = HRVSupabase(client: auth.client)
        guard let session = cloud else {
            guard loadedKey == account, discovery == nil else { return }
            discovery = Task {
                defer { if !Task.isCancelled { self.discovery = nil } }
                do {
                    let key = try await api.latestDevice(account: account)
                    guard !Task.isCancelled, self.account == account, self.loadedKey == account,
                          let key, HRVHistoryFiles.validKey(key) else { return }
                    self.activate(HRVCloudScope(account: account, deviceKey: key), legacyDevice: nil)
                } catch {
                    if !Task.isCancelled, self.account == account { self.retryLater(error) }
                }
            }
            return
        }
        Task {
            do {
                try await session.sync(using: api, current: {
                    self.isCurrent(session) ? self.samples : nil
                }, accept: { remote in
                    guard !remote.isEmpty else { return }
                    // Re-read current samples after every await: AllData may have added points meanwhile.
                    let combined = HRVHistoryLogic.merge(self.samples, remote, now: Date(), fromCloud: true)
                    guard combined != self.samples else { return }
                    guard self.files.saveCloudHistory(combined, account: account, key: session.scope.deviceKey) else {
                        throw HRVCloudDay.Invalid.localWrite
                    }
                    self.samples = combined
                })
                if self.isCurrent(session) { self.retrySeconds = 30 }
            } catch {
                if self.isCurrent(session) { self.retryLater(error) }
            }
        }
    }

    private func retryLater(_ error: Error) {
        guard retry == nil else { return }
        schemaUnavailable = HRVSupabase.missingMigration(error)
        let delay = schemaUnavailable ? 3600 : retrySeconds
        retrySeconds = min(1800, retrySeconds * 2)
        retry = Task {
            try? await Task.sleep(nanoseconds: UInt64(delay) * 1_000_000_000)
            guard !Task.isCancelled else { return }
            self.retry = nil
            self.schemaUnavailable = false
            self.requestSync()
        }
    }

    /// Counts only.
    func reportLine() -> String {
        let days = Set(samples.map { String($0.clock.prefix(10)) }).count
        return "hrvHistory import=\(lastImport.rawValue) added=\(added) stored=\(samples.count) days=\(days)"
    }
}
#endif
