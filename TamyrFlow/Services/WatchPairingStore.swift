import Foundation

/// Non-secret pairing record for one signed-in user.
/// Passwords are not stored. Auto-reconnect never uses the display name.
struct WatchPairingRecord: Codable, Equatable {
    var peripheralUUID: String
    var deviceAddress: String
    var deviceName: String
    var modelName: String
    var userID: String
    var autoConnectEnabled: Bool
    var reconnectPaused: Bool
    var lastVerifiedAt: Date
}

enum WatchPairingStore {
    private static let keyPrefix = "tamyrflow.watch.pairing."

    static func load(userID: String) -> WatchPairingRecord? {
        guard !userID.isEmpty,
              let data = UserDefaults.standard.data(forKey: keyPrefix + userID) else { return nil }
        return try? JSONDecoder().decode(WatchPairingRecord.self, from: data)
    }

    static func save(_ record: WatchPairingRecord) {
        guard !record.userID.isEmpty,
              WatchLinkLogic.isUsablePeripheralUUID(record.peripheralUUID) else { return }
        guard let data = try? JSONEncoder().encode(record) else { return }
        UserDefaults.standard.set(data, forKey: keyPrefix + record.userID)
    }

    static func clear(userID: String) {
        guard !userID.isEmpty else { return }
        UserDefaults.standard.removeObject(forKey: keyPrefix + userID)
    }
}
