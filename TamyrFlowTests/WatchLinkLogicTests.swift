import XCTest

final class WatchLinkLogicTests: XCTestCase {
    func testReconnectRequiresRealPeripheralUUID() {
        let saved = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
        XCTAssertTrue(WatchLinkLogic.matchesSavedDevice(scannedUUID: saved, savedUUID: saved))
        XCTAssertFalse(WatchLinkLogic.matchesSavedDevice(scannedUUID: "ET488", savedUUID: saved))
        XCTAssertFalse(WatchLinkLogic.matchesSavedDevice(scannedUUID: nil, savedUUID: saved))
        XCTAssertFalse(WatchLinkLogic.matchesSavedDevice(scannedUUID: saved, savedUUID: "ET488"))
        XCTAssertFalse(
            WatchLinkLogic.matchesSavedDevice(
                scannedUUID: "11111111-2222-3333-4444-555555555555",
                savedUUID: saved
            )
        )
    }

    func testDisplayNameIsNotAReconnectIdentifier() {
        XCTAssertFalse(WatchLinkLogic.isUsablePeripheralUUID("ET488"))
        XCTAssertFalse(WatchLinkLogic.isUsablePeripheralUUID(""))
        XCTAssertTrue(WatchLinkLogic.isUsablePeripheralUUID("AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"))
    }

    func testRestoreStopsWhenBluetoothIsOffOrPermissionDenied() {
        XCTAssertFalse(
            WatchLinkLogic.canStartRestore(
                bluetoothOn: false,
                permissionDenied: false,
                hasPairing: true,
                autoConnectEnabled: true,
                pausedByUser: false,
                alreadyConnected: false,
                restoreInFlight: false
            )
        )
        XCTAssertFalse(
            WatchLinkLogic.canStartRestore(
                bluetoothOn: true,
                permissionDenied: true,
                hasPairing: true,
                autoConnectEnabled: true,
                pausedByUser: false,
                alreadyConnected: false,
                restoreInFlight: false
            )
        )
    }

    func testRestoreDoesNotRestartAnActiveSessionOrASecondLoop() {
        XCTAssertFalse(
            WatchLinkLogic.canStartRestore(
                bluetoothOn: true,
                permissionDenied: false,
                hasPairing: true,
                autoConnectEnabled: true,
                pausedByUser: false,
                alreadyConnected: true,
                restoreInFlight: false
            )
        )
        XCTAssertFalse(
            WatchLinkLogic.canStartRestore(
                bluetoothOn: true,
                permissionDenied: false,
                hasPairing: true,
                autoConnectEnabled: true,
                pausedByUser: false,
                alreadyConnected: false,
                restoreInFlight: true
            )
        )
        XCTAssertTrue(
            WatchLinkLogic.canStartRestore(
                bluetoothOn: true,
                permissionDenied: false,
                hasPairing: true,
                autoConnectEnabled: true,
                pausedByUser: false,
                alreadyConnected: false,
                restoreInFlight: false
            )
        )
    }

    func testUserDisconnectAndDisabledAutoConnectPauseRestore() {
        XCTAssertEqual(
            WatchLinkLogic.phaseAfterUnexpectedDisconnect(
                autoConnectEnabled: true,
                pausedByUser: true,
                bluetoothOn: true
            ),
            .userDisconnected
        )
        XCTAssertEqual(
            WatchLinkLogic.phaseAfterUnexpectedDisconnect(
                autoConnectEnabled: false,
                pausedByUser: false,
                bluetoothOn: true
            ),
            .userDisconnected
        )
        XCTAssertEqual(
            WatchLinkLogic.phaseAfterUnexpectedDisconnect(
                autoConnectEnabled: true,
                pausedByUser: false,
                bluetoothOn: true
            ),
            .recovering
        )
    }

    func testStaleCallbacksAreIgnoredAndBackoffIsBounded() {
        XCTAssertTrue(WatchLinkLogic.shouldIgnoreCallback(eventGeneration: 1, currentGeneration: 2))
        XCTAssertFalse(WatchLinkLogic.shouldIgnoreCallback(eventGeneration: 4, currentGeneration: 4))
        XCTAssertEqual(WatchLinkLogic.backoffSeconds(attempt: 0), 1)
        XCTAssertEqual(WatchLinkLogic.backoffSeconds(attempt: 1), 2)
        XCTAssertEqual(WatchLinkLogic.backoffSeconds(attempt: 3), 8)
        XCTAssertEqual(WatchLinkLogic.backoffSeconds(attempt: 9), 16)
        XCTAssertEqual(WatchLinkLogic.maxRestoreAttempts, 4)
    }

    func testVerifiedSessionRequiresCurrentUserAndSavedPeripheral() {
        let saved = "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE"
        XCTAssertFalse(
            WatchLinkLogic.shouldAcceptVerifiedSession(
                hasSignedInUser: false,
                manualConnect: true,
                pausedByUser: false,
                scannedUUID: saved,
                savedUUID: nil
            )
        )
        XCTAssertFalse(
            WatchLinkLogic.shouldAcceptVerifiedSession(
                hasSignedInUser: true,
                manualConnect: false,
                pausedByUser: false,
                scannedUUID: saved,
                savedUUID: nil
            )
        )
        XCTAssertTrue(
            WatchLinkLogic.shouldAcceptVerifiedSession(
                hasSignedInUser: true,
                manualConnect: true,
                pausedByUser: false,
                scannedUUID: saved,
                savedUUID: nil
            )
        )
        XCTAssertFalse(
            WatchLinkLogic.shouldRestoreAfterDisconnect(
                userPaused: true,
                authBlocked: false,
                bluetoothOn: true,
                hasPairing: true,
                autoConnectEnabled: true
            )
        )
        XCTAssertFalse(
            WatchLinkLogic.shouldRestoreAfterDisconnect(
                userPaused: false,
                authBlocked: true,
                bluetoothOn: true,
                hasPairing: true,
                autoConnectEnabled: true
            )
        )
    }

    func testPasswordFailuresStopTheAuthLoop() {
        XCTAssertFalse(WatchLinkLogic.shouldStopAuthRetries(failureCount: 1))
        XCTAssertTrue(WatchLinkLogic.shouldStopAuthRetries(failureCount: 2))
    }

    func testPairingStoreKeepsUsersSeparateAndRejectsNameAsIdentifier() {
        let userA = "user-a-\(UUID().uuidString)"
        let userB = "user-b-\(UUID().uuidString)"
        defer {
            WatchPairingStore.clear(userID: userA)
            WatchPairingStore.clear(userID: userB)
        }

        let rejected = WatchPairingRecord(
            peripheralUUID: "ET488",
            deviceAddress: "",
            deviceName: "ET488",
            modelName: "ET488",
            userID: userA,
            autoConnectEnabled: true,
            reconnectPaused: false,
            lastVerifiedAt: Date()
        )
        WatchPairingStore.save(rejected)
        XCTAssertNil(WatchPairingStore.load(userID: userA))

        let saved = WatchPairingRecord(
            peripheralUUID: "AAAAAAAA-BBBB-CCCC-DDDD-EEEEEEEEEEEE",
            deviceAddress: "confirmed-address",
            deviceName: "ET488",
            modelName: "ET488",
            userID: userA,
            autoConnectEnabled: true,
            reconnectPaused: true,
            lastVerifiedAt: Date()
        )
        WatchPairingStore.save(saved)
        XCTAssertEqual(WatchPairingStore.load(userID: userA)?.reconnectPaused, true)
        XCTAssertEqual(WatchPairingStore.load(userID: userA)?.peripheralUUID, saved.peripheralUUID)
        XCTAssertNil(WatchPairingStore.load(userID: userB))

        WatchPairingStore.clear(userID: userA)
        XCTAssertNil(WatchPairingStore.load(userID: userA))
    }
}
