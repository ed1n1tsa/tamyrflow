import Foundation

enum WatchLinkPhase: String, Equatable {
    case bluetoothOff
    case unbound
    case searching
    case connecting
    case authorizing
    case connected
    case recovering
    case userDisconnected
    case failed
}

enum WatchLinkLogic {
    static let maxRestoreAttempts = 4
    static let scanWindowSeconds: TimeInterval = 12
    static let connectTimeoutSeconds: TimeInterval = 30
    static let sdkReconnectGraceSeconds: TimeInterval = 8
    static let maxPasswordFailures = 2

    static func isUsablePeripheralUUID(_ value: String) -> Bool {
        UUID(uuidString: value) != nil
    }

    static func backoffSeconds(attempt: Int) -> TimeInterval {
        let clamped = max(0, min(attempt, 4))
        return TimeInterval(1 << clamped)
    }

    /// Reconnect identity is the Core Bluetooth peripheral UUID only.
    /// `deviceAddress` is stored after verify, but the SDK may change it after the password check.
    static func matchesSavedDevice(
        scannedUUID: String?,
        savedUUID: String
    ) -> Bool {
        guard isUsablePeripheralUUID(savedUUID) else { return false }
        guard let scannedUUID, isUsablePeripheralUUID(scannedUUID) else { return false }
        return scannedUUID.caseInsensitiveCompare(savedUUID) == .orderedSame
    }

    static func shouldStopAuthRetries(failureCount: Int) -> Bool {
        failureCount >= maxPasswordFailures
    }

    static func shouldIgnoreCallback(eventGeneration: Int, currentGeneration: Int) -> Bool {
        eventGeneration != currentGeneration
    }

    static func canStartRestore(
        bluetoothOn: Bool,
        permissionDenied: Bool,
        hasPairing: Bool,
        autoConnectEnabled: Bool,
        pausedByUser: Bool,
        alreadyConnected: Bool,
        restoreInFlight: Bool
    ) -> Bool {
        bluetoothOn
            && !permissionDenied
            && hasPairing
            && autoConnectEnabled
            && !pausedByUser
            && !alreadyConnected
            && !restoreInFlight
    }

    static func shouldAcceptVerifiedSession(
        hasSignedInUser: Bool,
        manualConnect: Bool,
        pausedByUser: Bool,
        scannedUUID: String?,
        savedUUID: String?
    ) -> Bool {
        guard hasSignedInUser, !pausedByUser else { return false }
        guard let scannedUUID, isUsablePeripheralUUID(scannedUUID) else { return false }
        if manualConnect { return true }
        guard let savedUUID else { return false }
        return matchesSavedDevice(scannedUUID: scannedUUID, savedUUID: savedUUID)
    }

    static func shouldRestoreAfterDisconnect(
        userPaused: Bool,
        authBlocked: Bool,
        bluetoothOn: Bool,
        hasPairing: Bool,
        autoConnectEnabled: Bool
    ) -> Bool {
        bluetoothOn && hasPairing && autoConnectEnabled && !userPaused && !authBlocked
    }

    static func phaseAfterUnexpectedDisconnect(
        autoConnectEnabled: Bool,
        pausedByUser: Bool,
        bluetoothOn: Bool
    ) -> WatchLinkPhase {
        if !bluetoothOn { return .bluetoothOff }
        if pausedByUser || !autoConnectEnabled { return .userDisconnected }
        return .recovering
    }
}
