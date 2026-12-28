import Foundation
import Combine
import CoreBluetooth
import UIKit
import VeepooBleSDK

/// BLE + Veepoo central manager. SDK touch is deferred until `configureSDKIfNeeded()` so UIKit/CBCentralManager are ready (avoids launch crashes).
@MainActor
final class BleService: ObservableObject {
    @Published private(set) var scannedDevices: [ScanDevice] = []
    @Published private(set) var connectionStatus: DeviceConnectionStatus = .disconnected
    @Published private(set) var isBluetoothOn = false
    @Published private(set) var connectedDevice: VPPeripheralModel?
    @Published private(set) var batteryInfo: BatteryInfo?
    @Published private(set) var errorText: String?
    /// `true` only after `configureSDKIfNeeded()` successfully obtained the central manager. Avoids calling Veepoo APIs out of order (common crash).
    @Published private(set) var isSDKConfigured = false
    /// Human-readable BLE state for debugging (includes CoreBluetooth authorization on iOS 13.1+).
    @Published private(set) var bluetoothDiagnostic: String = ""
    /// `true` while BLE scan is active (after successful `startScan` until `stopScan`).
    @Published private(set) var isScanning = false
    /// `true` while Veepoo SDK has not yet created `CBCentralManager` (lazy). UI must not treat this as “Bluetooth off”.
    @Published private(set) var isPhoneBluetoothStatePending = true
    /// Beta-only session phase. Release keeps the previous `connectionStatus` UI rules.
    @Published private(set) var linkPhase: WatchLinkPhase = .unbound
    @Published private(set) var pairedDeviceName: String = ""
    @Published private(set) var autoConnectEnabled = false
    @Published private(set) var restoreAttemptCount = 0

    private var bleManager: VPBleCentralManage?
    private var scanMap: [String: ScanDevice] = [:]
    private var didConfigureSDK = false
    private var bluetoothWakeProbeTask: Task<Void, Never>?
    private var boundUserID: String?
    private var pairing: WatchPairingRecord?
    private var pausedByUser = false
    private var scanGeneration = 0
    private var connectGeneration = 0
    private var restoreGeneration = 0
    private var restoreTask: Task<Void, Never>?
    private var connectTimeoutTask: Task<Void, Never>?
    private var scanTimeoutTask: Task<Void, Never>?
    private var passwordFailureCount = 0
    private var userInitiatedDisconnect = false
    private var lastDisconnectReason = ""
    private var linkEvents: [String] = []
    private var restoreScanActive = false
    private var manualConnectFlag = false
    private var authBlocked = false
    private var passwordFailureGeneration = -1

    init() {
        // Intentionally empty — call configureSDKIfNeeded() after first frame (e.g. from ContentView.task).
    }

    /// Call once after the app window is up (main thread).
    func configureSDKIfNeeded() {
        guard !didConfigureSDK else { return }
        guard let manager = VPBleCentralManage.sharedBleManager() else {
            errorText = L10n.Err.veepooUnavailable
            return
        }
        didConfigureSDK = true
        bleManager = manager

        // Drop Veepoo day-dump parsers + catch BLE characteristic NSExceptions on connect.
        TFInstallAccurateSleepCrashGuard()

        // Official persistence path (wiki): assign VPPeripheralManage before any data APIs.
        manager.peripheralManage = VPPeripheralManage.shareVPPeripheralManager()

        manager.isLogEnable = true
        // Stay off until the user connects. After verify we flip this on so the SDK can
        // silently reclaim the band in background (with bluetooth-central) instead of
        // iOS showing “Accessory wants to open TamyrFlow” every few seconds.
        manager.automaticConnection = false
        // If YES, Veepoo SDK only shows devices with their manufacturer ID — easy to see "no devices".
        manager.manufacturerIDFilter = false

        manager.vpBleCentralManageChangeBlock = { [weak self] _ in
            Task { @MainActor in
                guard let self, let m = self.bleManager else { return }
                self.applyCentralBluetoothState(from: m)
                if !self.isBluetoothOn {
                    self.connectionStatus = .disconnected
                    #if TAMYRFLOW_BETA
                    self.handleBluetoothBecameUnavailable()
                    #endif
                } else {
                    #if TAMYRFLOW_BETA
                    self.handleBluetoothBecameAvailable()
                    #endif
                }
            }
        }

        manager.vpBleConnectStateChangeBlock = { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                self.connectionStatus = Self.mapConnectionState(state)
                if state.rawValue == 3 { // VPDeviceConnectStateVerifyPasswordSuccess
                    #if TAMYRFLOW_BETA
                    let session = self.connectGeneration
                    self.handleVerifiedConnection(session: session)
                    #else
                    self.connectedDevice = self.bleManager?.peripheralModel
                    // Allow SDK auto-reconnect while the user remains paired.
                    self.bleManager?.automaticConnection = true
                    #endif
                }
                #if TAMYRFLOW_BETA
                if state.rawValue == 2 { // VPDeviceConnectStateConnect
                    self.markAuthorizingIfNeeded()
                }
                if state.rawValue == 4 { // VPDeviceConnectStateVerifyPasswordFailure
                    self.handlePasswordFailure(session: self.connectGeneration)
                }
                #endif
                if state.rawValue == 0 {
                    self.connectedDevice = nil
                    self.batteryInfo = nil
                    #if TAMYRFLOW_BETA
                    self.handleSDKDisconnect()
                    #endif
                }
                // Linking often wakes the lazy CBCentralManager — refresh phone BT row immediately.
                if let m = self.bleManager {
                    self.applyCentralBluetoothState(from: m)
                }
            }
        }

        isSDKConfigured = true

        // SDK callback often fires only on *changes*. If Bluetooth was already on at launch, read CBCentralManager.state now.
        applyCentralBluetoothState(from: manager)
        scheduleBluetoothStateRefresh()
        scheduleBluetoothWakeProbe()
        #if TAMYRFLOW_BETA
        reconcileSession(trigger: "sdk_ready")
        #endif
    }

    /// Call when returning from Settings (e.g. after enabling Bluetooth permission).
    func refreshBluetoothStateIfConfigured() {
        guard let m = bleManager else { return }
        applyCentralBluetoothState(from: m)
        if m.centralManager == nil {
            scheduleBluetoothWakeProbe()
        }
    }

    /// Poll until SDK exposes `CBCentralManager` (otherwise UI looked “BT off” until any command e.g. Auto HR).
    private func scheduleBluetoothWakeProbe() {
        bluetoothWakeProbeTask?.cancel()
        bluetoothWakeProbeTask = Task { @MainActor in
            for _ in 0..<50 {
                guard !Task.isCancelled else { return }
                guard let m = bleManager else { return }
                applyCentralBluetoothState(from: m)
                if m.centralManager != nil { return }
                try? await Task.sleep(nanoseconds: 400_000_000)
            }
            guard let m = bleManager else { return }
            applyCentralBluetoothState(from: m)
        }
    }

    /// Re-read `CBCentralManager.state` after a short delay (state is often `.unknown` for a moment right after init).
    private func scheduleBluetoothStateRefresh() {
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let m = bleManager else { return }
            applyCentralBluetoothState(from: m)
            try? await Task.sleep(nanoseconds: 750_000_000)
            guard let m2 = bleManager else { return }
            applyCentralBluetoothState(from: m2)
        }
    }

    /// Single source of truth from Core Bluetooth (matches `VPCentralManagerState` 0…5).
    private func applyCentralBluetoothState(from manager: VPBleCentralManage) {
        let authText: String
        if #available(iOS 13.1, *) {
            authText = " auth=\(CBManager.authorization.rawValue)"
        } else {
            authText = ""
        }

        guard let cm = manager.centralManager else {
            // SDK may create `CBCentralManager` lazily — don’t treat as “powered off” forever.
            isPhoneBluetoothStatePending = true
            isBluetoothOn = false
            bluetoothDiagnostic = "centralManager=nil\(authText) (SDK still initializing — try Start scan)"
            return
        }
        isPhoneBluetoothStatePending = false
        let state = cm.state
        let wasBluetoothOn = isBluetoothOn
        isBluetoothOn = (state == .poweredOn)
        bluetoothDiagnostic = "CBCentralManager.state=\(state.rawValue)\(authText)"
        #if TAMYRFLOW_BETA
        if !wasBluetoothOn && isBluetoothOn {
            Task { @MainActor in
                self.reconcileSession(trigger: "bluetooth_ready")
            }
        }
        #endif

        switch state {
        case .unauthorized:
            errorText = L10n.Err.btPermissionDetail
        case .poweredOff:
            errorText = L10n.Err.btOff
        case .unsupported:
            errorText = L10n.Err.btUnsupported
        case .poweredOn:
            clearBluetoothOnlyErrors()
        case .unknown, .resetting:
            clearBluetoothOnlyErrors()
        @unknown default:
            break
        }

        if #available(iOS 13.1, *) {
            switch CBManager.authorization {
            case .denied, .restricted:
                errorText = L10n.Err.btPermission
            case .notDetermined, .allowedAlways:
                break
            @unknown default:
                break
            }
        }
    }

    private func clearBluetoothOnlyErrors() {
        guard let e = errorText else { return }
        let bt: Set<String> = [
            L10n.Err.btPermission,
            L10n.Err.btPermissionDetail,
            L10n.Err.btOff,
            L10n.Err.btUnsupported,
            L10n.Err.btScan,
        ]
        if bt.contains(e) {
            errorText = nil
        }
    }

    /// Only these states make scanning pointless; `.unknown` often appears briefly and should still allow a scan attempt.
    private func shouldBlockScan(central: CBCentralManager?) -> Bool {
        if #available(iOS 13.1, *) {
            switch CBManager.authorization {
            case .denied, .restricted:
                return true
            case .notDetermined, .allowedAlways:
                break
            @unknown default:
                break
            }
        }
        guard let cm = central else { return false }
        switch cm.state {
        case .poweredOff, .unsupported, .unauthorized:
            return true
        case .unknown, .resetting, .poweredOn:
            return false
        @unknown default:
            return false
        }
    }

    func openAppSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }

    /// Ready for watch commands. Beta requires verified pairing; Release keeps the previous rule.
    var isWatchSessionReady: Bool {
        #if TAMYRFLOW_BETA
        linkPhase == .connected && connectionStatus == .verified
        #else
        connectionStatus == .connected || connectionStatus == .verified
        #endif
    }

    /// Localized session label. Beta uses the unified link phase; Release keeps the previous SDK label.
    var linkStatusLabel: String {
        #if TAMYRFLOW_BETA
        linkPhase.localizedLabel
        #else
        connectionStatus.localizedLabel
        #endif
    }

    var hasSavedPairing: Bool {
        #if TAMYRFLOW_BETA
        pairing != nil
        #else
        false
        #endif
    }

    func startScan() {
        configureSDKIfNeeded()
        #if TAMYRFLOW_BETA
        cancelRestore(reason: "manual_scan")
        #endif
        if let m = bleManager {
            applyCentralBluetoothState(from: m)
        }
        if shouldBlockScan(central: bleManager?.centralManager) {
            isScanning = false
            if errorText == nil {
                errorText = L10n.Err.btScan
            }
            return
        }
        errorText = nil
        scannedDevices = []
        scanMap.removeAll()
        isScanning = true
        scanGeneration += 1
        let generation = scanGeneration
        bleManager?.veepooSDKStartScanDeviceAndReceiveScanningDevice { [weak self] model in
            guard let self else { return }
            Task { @MainActor in
                guard generation == self.scanGeneration else { return }
                guard let model else { return }
                let address = model.deviceAddress ?? ""
                let key = address.isEmpty ? (model.deviceName ?? UUID().uuidString) : address
                let item = ScanDevice(
                    id: key,
                    name: model.deviceName ?? "Unknown Device",
                    address: address,
                    rssi: model.rssi?.intValue ?? 0,
                    rawModel: model
                )
                self.scanMap[key] = item
                self.scannedDevices = self.scanMap.values.sorted(by: { $0.rssi > $1.rssi })
            }
        }
    }

    func stopScan() {
        scanGeneration += 1
        #if TAMYRFLOW_BETA
        scanTimeoutTask?.cancel()
        scanTimeoutTask = nil
        restoreScanActive = false
        #endif
        isScanning = false
        bleManager?.veepooSDKStopScanDevice()
    }

    func connect(_ device: ScanDevice) {
        configureSDKIfNeeded()
        #if TAMYRFLOW_BETA
        cancelRestore(reason: "manual_connect")
        manualConnectFlag = true
        connectGeneration += 1
        let generation = connectGeneration
        passwordFailureCount = 0
        userInitiatedDisconnect = false
        pausedByUser = false
        authBlocked = false
        setLinkPhase(.connecting)
        scheduleConnectTimeout(generation: generation)
        #endif
        stopScan()
        connectionStatus = .connecting
        // Enable SDK auto-reconnect for this pairing session (needed for silent background reclaim).
        bleManager?.automaticConnection = true
        bleManager?.veepooSDKConnectDevice(device.rawModel) { [weak self] state in
            Task { @MainActor in
                guard let self else { return }
                #if TAMYRFLOW_BETA
                guard generation == self.connectGeneration else { return }
                #endif
                self.connectionStatus = Self.mapDeviceConnectState(state)
                #if TAMYRFLOW_BETA
                if state.rawValue == 4 {
                    self.handleVerifiedConnection(session: generation)
                } else if state.rawValue == 5 {
                    self.handlePasswordFailure(session: generation)
                } else if state.rawValue == 2 {
                    self.markAuthorizingIfNeeded()
                } else if state.rawValue == 3 || state.rawValue == 6 {
                    self.manualConnectFlag = false
                    self.setLinkPhase(.failed)
                }
                #endif
            }
        }
    }

    /// User-initiated disconnect.
    /// Beta keeps the pairing and pauses automatic attempts until the user connects again.
    /// Release keeps the previous disconnect behavior.
    func disconnect() {
        #if TAMYRFLOW_BETA
        userInitiatedDisconnect = true
        pausedByUser = true
        manualConnectFlag = false
        connectGeneration += 1
        persistReconnectPause(true)
        cancelRestore(reason: "user_disconnect")
        bleManager?.automaticConnection = false
        bleManager?.veepooSDKDisconnectDevice()
        connectedDevice = nil
        batteryInfo = nil
        connectionStatus = .disconnected
        setLinkPhase(pairing == nil ? .unbound : .userDisconnected)
        recordEvent("user_disconnect")
        #else
        bleManager?.automaticConnection = false
        bleManager?.veepooSDKDisconnectDevice()
        #endif
    }

    /// Keep the Veepoo central warm when returning to foreground / after background BLE wake.
    func prepareForBackgroundBLE() {
        configureSDKIfNeeded()
        refreshBluetoothStateIfConfigured()
    }

    func readBattery() {
        configureSDKIfNeeded()
        guard bleManager?.isConnected == true else {
            errorText = L10n.Err.readBattery
            return
        }
        bleManager?.peripheralManage.veepooSDKReadDeviceBatteryAndChargeInfo { [weak self] isPercent, chargeState, lowBat, battery in
            Task { @MainActor in
                self?.batteryInfo = BatteryInfo(
                    isPercent: isPercent,
                    isLowBattery: lowBat,
                    battery: Int(battery),
                    chargeState: chargeState
                )
            }
        }
    }

    func readBatteryAsync() async {
        configureSDKIfNeeded()
        guard bleManager?.isConnected == true else { return }
        await withCheckedContinuation { (cont: CheckedContinuation<Void, Never>) in
            var resumed = false
            let finish: () -> Void = {
                guard !resumed else { return }
                resumed = true
                cont.resume()
            }
            bleManager?.peripheralManage.veepooSDKReadDeviceBatteryAndChargeInfo { [weak self] isPercent, chargeState, lowBat, battery in
                Task { @MainActor in
                    self?.batteryInfo = BatteryInfo(
                        isPercent: isPercent,
                        isLowBattery: lowBat,
                        battery: Int(battery),
                        chargeState: chargeState
                    )
                    finish()
                }
            }
            // SDK sometimes never calls back — do not leak the continuation (freezes awaiters).
            Task {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                finish()
            }
        }
    }

    // MARK: - Watch faces (built-in styles)

    /// Number of built-in dial styles the connected band exposes (`1…count`). `0` = unsupported.
    var builtInDialStyleCount: Int {
        guard let model = bleManager?.peripheralModel else { return 0 }
        return max(Int(model.screenTypes), Int(model.dialCount))
    }

    /// Read current built-in dial style index (1-based). Nil if unsupported / failed.
    func readBuiltInDialStyle() async -> Int? {
        configureSDKIfNeeded()
        guard bleManager?.isConnected == true,
              let manage = bleManager?.peripheralManage,
              builtInDialStyleCount > 0 else { return nil }

        return await withCheckedContinuation { (cont: CheckedContinuation<Int?, Never>) in
            var resumed = false
            let finish: (Int?) -> Void = { value in
                guard !resumed else { return }
                resumed = true
                cont.resume(returning: value)
            }
            manage.veepooSDKSettingDeviceScreenStyle(
                0,
                settingMode: 2,
                dialType: VPDeviceDialType(rawValue: 0)!
            ) { _, style, success in
                Task { @MainActor in
                    finish(success && style > 0 ? Int(style) : nil)
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                finish(nil)
            }
        }
    }

    /// Apply built-in dial style (`1…builtInDialStyleCount`).
    @discardableResult
    func setBuiltInDialStyle(_ style: Int) async -> Bool {
        configureSDKIfNeeded()
        let count = builtInDialStyleCount
        guard bleManager?.isConnected == true,
              let manage = bleManager?.peripheralManage,
              count > 0,
              (1...count).contains(style) else { return false }

        return await withCheckedContinuation { (cont: CheckedContinuation<Bool, Never>) in
            var resumed = false
            let finish: (Bool) -> Void = { ok in
                guard !resumed else { return }
                resumed = true
                cont.resume(returning: ok)
            }
            manage.veepooSDKSettingDeviceScreenStyle(
                Int32(style),
                settingMode: 1,
                dialType: VPDeviceDialType(rawValue: 0)!
            ) { _, resultStyle, success in
                Task { @MainActor in
                    finish(success && Int(resultStyle) == style)
                }
            }
            Task {
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                finish(false)
            }
        }
    }

    private static func mapConnectionState(_ state: VPDeviceConnectState) -> DeviceConnectionStatus {
        switch state.rawValue {
        case 0: return .disconnected
        case 1: return .connecting
        case 2: return .connected
        case 3: return .verified
        case 4: return .failed
        case 6: return .timeout
        default: return .disconnected
        }
    }

    private static func mapDeviceConnectState(_ state: DeviceConnectState) -> DeviceConnectionStatus {
        switch state.rawValue {
        case 1: return .connecting
        case 2: return .connected
        case 4: return .verified
        case 3, 5: return .failed
        case 6: return .timeout
        default: return .disconnected
        }
    }
}

#if TAMYRFLOW_BETA
extension BleService {
    func bindSignedInUser(_ userID: String?) {
        let next = userID?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !next.isEmpty else { return }
        if let current = boundUserID, current != next {
            recordEvent("account_switch")
            cancelRestore(reason: "account_switch")
            connectGeneration += 1
            manualConnectFlag = false
            disconnectWatchKeepingPairing(clearConnected: true)
            WatchPairingStore.clear(userID: current)
            pairing = nil
            pausedByUser = false
        }
        boundUserID = next
        pairing = WatchPairingStore.load(userID: next)
        pausedByUser = pairing?.reconnectPaused ?? false
        authBlocked = false
        publishPairing()
        refreshIdlePhase()
        reconcileSession(trigger: "user_bound")
    }

    func handleSignedOut() {
        recordEvent("signed_out")
        cancelRestore(reason: "signed_out")
        connectGeneration += 1
        manualConnectFlag = false
        authBlocked = false
        if let userID = boundUserID {
            WatchPairingStore.clear(userID: userID)
        }
        pairing = nil
        boundUserID = nil
        pausedByUser = false
        autoConnectEnabled = false
        pairedDeviceName = ""
        disconnectWatchKeepingPairing(clearConnected: true)
        setLinkPhase(.unbound)
    }

    func setAutoConnectEnabled(_ enabled: Bool) {
        guard var record = pairing else { return }
        record.autoConnectEnabled = enabled
        pairing = record
        WatchPairingStore.save(record)
        autoConnectEnabled = enabled
        recordEvent(enabled ? "auto_connect_on" : "auto_connect_off")
        if enabled, !pausedByUser {
            bleManager?.automaticConnection = linkPhase == .connected
            reconcileSession(trigger: "auto_connect_enabled")
        } else if !enabled {
            cancelRestore(reason: "auto_connect_off")
            bleManager?.automaticConnection = false
            if linkPhase != .connected {
                setLinkPhase(.userDisconnected)
            }
        }
    }

    func reconnectSavedWatch() {
        guard pairing != nil else { return }
        pausedByUser = false
        userInitiatedDisconnect = false
        authBlocked = false
        persistReconnectPause(false)
        restoreAttemptCount = 0
        recordEvent("manual_reconnect")
        reconcileSession(trigger: "manual_reconnect", allowManualRestore: true)
    }

    func forgetPairedWatch() {
        recordEvent("forget")
        cancelRestore(reason: "forget")
        connectGeneration += 1
        manualConnectFlag = false
        authBlocked = false
        if let userID = boundUserID {
            WatchPairingStore.clear(userID: userID)
        }
        pairing = nil
        pausedByUser = false
        autoConnectEnabled = false
        pairedDeviceName = ""
        disconnectWatchKeepingPairing(clearConnected: true)
        setLinkPhase(.unbound)
    }

    /// Compare app state with the SDK. Does not recreate an already verified session.
    func reconcileSession(trigger: String, allowManualRestore: Bool = false) {
        configureSDKIfNeeded()
        guard isSDKConfigured else { return }
        refreshBluetoothStateIfConfigured()
        recordEvent("reconcile_\(trigger)")

        if isBluetoothPermissionDenied {
            cancelRestore(reason: "permission_denied")
            setLinkPhase(.failed)
            return
        }
        if !isPhoneBluetoothStatePending && !isBluetoothOn {
            cancelRestore(reason: "bluetooth_off")
            setLinkPhase(pairing == nil ? .unbound : .bluetoothOff)
            return
        }
        if adoptVerifiedSDKSessionIfMatching() {
            return
        }
        if pairing == nil {
            if linkPhase == .connecting || linkPhase == .authorizing { return }
            setLinkPhase(.unbound)
            return
        }
        if authBlocked {
            setLinkPhase(.failed)
            return
        }
        if pausedByUser || (pairing?.autoConnectEnabled == false && !allowManualRestore) {
            if connectionStatus != .verified {
                setLinkPhase(.userDisconnected)
            }
            return
        }
        if restoreTask != nil { return }
        startRestoreLoop(trigger: trigger)
    }

    func bluetoothLinkReport() -> String {
        var lines: [String] = []
        lines.append("TAMYRFLOW BLE")
        lines.append("bluetooth=\(isBluetoothOn ? "on" : (isPhoneBluetoothStatePending ? "pending" : "off"))")
        lines.append("savedDevice=\(pairing == nil ? "no" : "yes")")
        lines.append("autoConnect=\(autoConnectEnabled ? "yes" : "no")")
        lines.append("pausedByUser=\(pausedByUser ? "yes" : "no")")
        lines.append("sdkConfigured=\(isSDKConfigured ? "yes" : "no")")
        lines.append("sdkConnected=\(bleManager?.isConnected == true ? "yes" : "no")")
        lines.append("sdkAutomaticConnection=\(bleManager?.automaticConnection == true ? "yes" : "no")")
        lines.append("appStatus=\(connectionStatus.rawValue)")
        lines.append("linkPhase=\(linkPhase.rawValue)")
        lines.append("verified=\(connectionStatus == .verified && linkPhase == .connected ? "yes" : "no")")
        lines.append("restoreAttempts=\(restoreAttemptCount)")
        lines.append("lastDisconnect=\(lastDisconnectReason.isEmpty ? "none" : lastDisconnectReason)")
        lines.append("events:")
        lines.append(contentsOf: linkEvents)
        lines.append(contentsOf: WatchFullSyncService.shared.reportLines())
        lines.append(contentsOf: MetricHistorySyncService.shared.reportLines())
        lines.append(contentsOf: WatchMonitoringService.shared.reportLines())
        lines.append(contentsOf: ManualStoreCheckService.shared.reportLines())
        lines.append(contentsOf: HRVDiagnosticsService.read(ble: self).reportLines())
        lines.append(HRVHistoryStore.shared.reportLine())
        return lines.joined(separator: "\n")
    }

    /// Address the SDK keys its local tables by, also while the watch is away.
    var pairedDeviceAddress: String? { pairing?.deviceAddress }

    /// Address of the watch paired by this account.
    func pairedDeviceAddress(of userID: String) -> String? {
        guard boundUserID == userID, let pairing, pairing.userID == userID else { return nil }
        let address = pairing.deviceAddress.trimmingCharacters(in: .whitespacesAndNewlines)
        return address.isEmpty ? nil : address
    }

    fileprivate func handleVerifiedConnection(session: Int) {
        guard session == connectGeneration else {
            recordEvent("verify_ignored_stale")
            return
        }
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        guard let model = bleManager?.peripheralModel else {
            recordEvent("verify_without_model")
            return
        }
        guard let peripheral = model.peripheral else {
            recordEvent("verify_missing_identifier")
            return
        }
        let uuid = peripheral.identifier.uuidString
        guard WatchLinkLogic.isUsablePeripheralUUID(uuid) else {
            recordEvent("verify_missing_identifier")
            return
        }

        guard WatchLinkLogic.shouldAcceptVerifiedSession(
            hasSignedInUser: boundUserID != nil,
            manualConnect: manualConnectFlag,
            pausedByUser: pausedByUser,
            scannedUUID: uuid,
            savedUUID: pairing?.peripheralUUID
        ) else {
            recordEvent("verify_rejected")
            disconnectWatchKeepingPairing(clearConnected: true)
            setLinkPhase(pairing == nil ? .unbound : (pausedByUser ? .userDisconnected : .recovering))
            return
        }

        connectedDevice = model
        connectionStatus = .verified
        bleManager?.automaticConnection = true
        if let userID = boundUserID {
            let name = model.deviceName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let record = WatchPairingRecord(
                peripheralUUID: uuid,
                deviceAddress: model.deviceAddress ?? pairing?.deviceAddress ?? "",
                deviceName: name.isEmpty ? (pairing?.deviceName ?? "") : name,
                modelName: name.isEmpty ? (pairing?.modelName ?? "") : name,
                userID: userID,
                autoConnectEnabled: pairing?.autoConnectEnabled ?? true,
                reconnectPaused: false,
                lastVerifiedAt: Date()
            )
            pairing = record
            WatchPairingStore.save(record)
            publishPairing()
        }
        manualConnectFlag = false
        passwordFailureCount = 0
        restoreAttemptCount = 0
        cancelRestore(reason: "verified")
        bleManager?.automaticConnection = pairing?.autoConnectEnabled != false && !pausedByUser
        setLinkPhase(.connected)
        recordEvent("verified")
    }

    fileprivate func markAuthorizingIfNeeded() {
        guard connectionStatus != .verified else { return }
        setLinkPhase(.authorizing)
        recordEvent("authorizing")
    }

    fileprivate func handlePasswordFailure(session: Int) {
        guard session == connectGeneration else { return }
        if passwordFailureGeneration == session { return }
        passwordFailureGeneration = session
        passwordFailureCount += 1
        recordEvent("password_failed")
        if WatchLinkLogic.shouldStopAuthRetries(failureCount: passwordFailureCount) {
            cancelRestore(reason: "auth_loop")
            connectGeneration += 1
            bleManager?.automaticConnection = false
            bleManager?.veepooSDKDisconnectDevice()
            authBlocked = true
            manualConnectFlag = false
            setLinkPhase(.failed)
            errorText = L10n.Err.btScan
        } else {
            setLinkPhase(.failed)
        }
    }

    fileprivate func handleSDKDisconnect() {
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        lastDisconnectReason = userInitiatedDisconnect ? "user" : "link_lost"
        recordEvent("disconnected")
        if userInitiatedDisconnect || pausedByUser {
            userInitiatedDisconnect = false
            setLinkPhase(pairing == nil ? .unbound : .userDisconnected)
            return
        }
        if !isBluetoothOn {
            setLinkPhase(pairing == nil ? .unbound : .bluetoothOff)
            return
        }
        guard WatchLinkLogic.shouldRestoreAfterDisconnect(
            userPaused: pausedByUser,
            authBlocked: authBlocked,
            bluetoothOn: isBluetoothOn,
            hasPairing: pairing != nil,
            autoConnectEnabled: pairing?.autoConnectEnabled == true
        ) else {
            setLinkPhase(authBlocked ? .failed : (pairing == nil ? .unbound : .userDisconnected))
            return
        }
        setLinkPhase(.recovering)
        startRestoreLoop(trigger: "disconnect")
    }

    fileprivate func handleBluetoothBecameUnavailable() {
        cancelRestore(reason: "bluetooth_off")
        lastDisconnectReason = "bluetooth_off"
        recordEvent("bluetooth_off")
        if connectionStatus != .verified {
            connectedDevice = nil
        }
        setLinkPhase(pairing == nil ? .unbound : .bluetoothOff)
    }

    fileprivate func handleBluetoothBecameAvailable() {
        recordEvent("bluetooth_on")
        reconcileSession(trigger: "bluetooth_on")
    }

    fileprivate func cancelRestore(reason: String) {
        restoreGeneration += 1
        restoreTask?.cancel()
        restoreTask = nil
        connectTimeoutTask?.cancel()
        connectTimeoutTask = nil
        if restoreScanActive {
            stopScan()
        }
        if reason != "verified" {
            recordEvent("restore_cancel_\(reason)")
        }
    }

    fileprivate func setLinkPhase(_ phase: WatchLinkPhase) {
        linkPhase = phase
    }

    fileprivate func recordEvent(_ name: String) {
        let stamp = ISO8601DateFormatter().string(from: Date())
        linkEvents.append("\(stamp) \(name)")
        if linkEvents.count > 40 {
            linkEvents.removeFirst(linkEvents.count - 40)
        }
    }

    fileprivate func scheduleConnectTimeout(generation: Int) {
        connectTimeoutTask?.cancel()
        connectTimeoutTask = Task { @MainActor in
            let nanos = UInt64(WatchLinkLogic.connectTimeoutSeconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: nanos)
            guard !Task.isCancelled, generation == self.connectGeneration else { return }
            guard self.connectionStatus != .verified else { return }
            self.recordEvent("connect_timeout")
            self.connectionStatus = .timeout
            self.manualConnectFlag = false
            self.bleManager?.veepooSDKDisconnectDevice()
            if self.restoreTask == nil {
                self.setLinkPhase(.failed)
            }
        }
    }

    private func persistReconnectPause(_ paused: Bool) {
        guard var record = pairing else { return }
        record.reconnectPaused = paused
        pairing = record
        WatchPairingStore.save(record)
    }

    private func publishPairing() {
        pairedDeviceName = pairing?.deviceName ?? ""
        autoConnectEnabled = pairing?.autoConnectEnabled ?? false
    }

    private func refreshIdlePhase() {
        if pairing == nil {
            setLinkPhase(.unbound)
        } else if pausedByUser || pairing?.autoConnectEnabled == false {
            setLinkPhase(.userDisconnected)
        }
    }

    private var isBluetoothPermissionDenied: Bool {
        if #available(iOS 13.1, *) {
            switch CBManager.authorization {
            case .denied, .restricted: return true
            default: return false
            }
        }
        return false
    }

    private func adoptVerifiedSDKSessionIfMatching() -> Bool {
        guard bleManager?.isConnected == true,
              let model = bleManager?.peripheralModel,
              let peripheral = model.peripheral else { return false }
        let uuid = peripheral.identifier.uuidString
        guard WatchLinkLogic.shouldAcceptVerifiedSession(
            hasSignedInUser: boundUserID != nil,
            manualConnect: false,
            pausedByUser: pausedByUser,
            scannedUUID: uuid,
            savedUUID: pairing?.peripheralUUID
        ) else { return false }
        // Connected is shown only after the SDK reports a verified password.
        guard connectionStatus == .verified else { return false }
        connectedDevice = model
        bleManager?.automaticConnection = pairing?.autoConnectEnabled == true && !pausedByUser
        setLinkPhase(.connected)
        return true
    }

    private func disconnectWatchKeepingPairing(clearConnected: Bool) {
        bleManager?.automaticConnection = false
        bleManager?.veepooSDKDisconnectDevice()
        if clearConnected {
            connectedDevice = nil
            batteryInfo = nil
            connectionStatus = .disconnected
        }
    }

    private func startRestoreLoop(trigger: String) {
        guard restoreTask == nil else { return }
        guard WatchLinkLogic.canStartRestore(
            bluetoothOn: isBluetoothOn,
            permissionDenied: isBluetoothPermissionDenied,
            hasPairing: pairing != nil,
            autoConnectEnabled: pairing?.autoConnectEnabled == true,
            pausedByUser: pausedByUser,
            alreadyConnected: linkPhase == .connected && connectionStatus == .verified,
            restoreInFlight: false
        ) else { return }

        restoreAttemptCount = 0
        restoreGeneration += 1
        let generation = restoreGeneration
        setLinkPhase(trigger == "disconnect" ? .recovering : .searching)
        recordEvent("restore_start")
        restoreTask = Task { @MainActor in
            defer {
                if generation == self.restoreGeneration {
                    self.restoreTask = nil
                }
            }
            // Let the SDK automaticConnection try first. Do not scan while it is connecting.
            self.bleManager?.automaticConnection = true
            let grace = UInt64(WatchLinkLogic.sdkReconnectGraceSeconds * 1_000_000_000)
            try? await Task.sleep(nanoseconds: grace)
            guard !Task.isCancelled, generation == self.restoreGeneration else { return }
            if self.adoptVerifiedSDKSessionIfMatching() { return }

            var sdkWaitSeconds = 0
            while self.restoreAttemptCount < WatchLinkLogic.maxRestoreAttempts {
                guard !Task.isCancelled, generation == self.restoreGeneration else { return }
                if self.isBluetoothPermissionDenied || !self.isBluetoothOn {
                    self.cancelRestore(reason: self.isBluetoothOn ? "permission_denied" : "bluetooth_off")
                    return
                }
                if self.connectionStatus == .connecting || self.connectionStatus == .connected {
                    self.setLinkPhase(.authorizing)
                    sdkWaitSeconds += 1
                    if sdkWaitSeconds >= Int(WatchLinkLogic.connectTimeoutSeconds) {
                        self.recordEvent("sdk_connect_wait_timeout")
                        self.bleManager?.veepooSDKDisconnectDevice()
                        self.connectionStatus = .timeout
                        sdkWaitSeconds = 0
                        self.restoreAttemptCount += 1
                        continue
                    }
                    try? await Task.sleep(nanoseconds: 1_000_000_000)
                    if self.adoptVerifiedSDKSessionIfMatching() { return }
                    continue
                }
                sdkWaitSeconds = 0
                self.restoreAttemptCount += 1
                self.setLinkPhase(.searching)
                let found = await self.scanForSavedPeripheral(generation: generation)
                guard !Task.isCancelled, generation == self.restoreGeneration else { return }
                if let found {
                    self.setLinkPhase(.connecting)
                    self.connectGeneration += 1
                    let connectID = self.connectGeneration
                    self.scheduleConnectTimeout(generation: connectID)
                    self.bleManager?.veepooSDKConnectDevice(found) { [weak self] state in
                        Task { @MainActor in
                            guard let self, connectID == self.connectGeneration else { return }
                            self.connectionStatus = Self.mapDeviceConnectState(state)
                            if state.rawValue == 4 {
                                self.handleVerifiedConnection(session: connectID)
                            } else if state.rawValue == 5 {
                                self.handlePasswordFailure(session: connectID)
                            } else if state.rawValue == 2 {
                                self.markAuthorizingIfNeeded()
                            }
                        }
                    }
                    let wait = UInt64(WatchLinkLogic.connectTimeoutSeconds * 1_000_000_000)
                    try? await Task.sleep(nanoseconds: wait)
                    if self.adoptVerifiedSDKSessionIfMatching() || self.linkPhase == .connected { return }
                }
                let delay = WatchLinkLogic.backoffSeconds(attempt: self.restoreAttemptCount - 1)
                let delayNanos = UInt64(delay * 1_000_000_000)
                try? await Task.sleep(nanoseconds: delayNanos)
            }
            if self.linkPhase != .connected {
                self.setLinkPhase(.failed)
                self.recordEvent("restore_exhausted")
            }
        }
    }

    private func scanForSavedPeripheral(generation: Int) async -> VPPeripheralModel? {
        guard let saved = pairing?.peripheralUUID else { return nil }
        guard !shouldBlockScan(central: bleManager?.centralManager) else { return nil }
        scanGeneration += 1
        let scanID = scanGeneration
        restoreScanActive = true
        isScanning = true
        var matched: VPPeripheralModel?
        bleManager?.veepooSDKStartScanDeviceAndReceiveScanningDevice { [weak self] model in
            Task { @MainActor in
                guard let self, scanID == self.scanGeneration, generation == self.restoreGeneration else { return }
                guard let model else { return }
                guard let peripheral = model.peripheral else { return }
                let uuid = peripheral.identifier.uuidString
                if WatchLinkLogic.matchesSavedDevice(scannedUUID: uuid, savedUUID: saved) {
                    matched = model
                }
            }
        }
        let deadline = Date().addingTimeInterval(WatchLinkLogic.scanWindowSeconds)
        while Date() < deadline, matched == nil {
            if Task.isCancelled || generation != restoreGeneration { break }
            try? await Task.sleep(nanoseconds: 250_000_000)
        }
        if scanID == scanGeneration {
            stopScan()
        }
        return matched
    }
}
#endif

