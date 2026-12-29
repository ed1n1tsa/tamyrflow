#if TAMYRFLOW_BETA
import XCTest

@MainActor
private final class HRVTestTransport: HRVCloudTransport {
    var remote: [HRVCloudDay] = []
    var batches: [[HRVCloudDay]] = []
    var reads = 0
    var offline = false
    var duringWrite: (() async throws -> Void)?

    func fetch(_ scope: HRVCloudScope) async throws -> [HRVCloudDay] {
        reads += 1
        if offline { throw URLError(.notConnectedToInternet) }
        return remote
    }

    func merge(_ days: [HRVCloudDay], for scope: HRVCloudScope) async throws -> [HRVCloudDay] {
        batches.append(days)
        let action = duringWrite
        duringWrite = nil
        try await action?()
        if offline { throw URLError(.notConnectedToInternet) }
        return days
    }
}

final class HRVCloudSyncTests: XCTestCase {
    private let scope = HRVCloudScope(account: "first", deviceKey: "watch")
    private let midnight = Date(timeIntervalSince1970: 1_767_225_600) // 2026-01-01 UTC

    private func sample(_ seconds: Int, zone: Int = 0, value: Double = 40) -> HRVSample {
        let at = midnight.addingTimeInterval(Double(seconds))
        let cal = HRVDiagnosticsLogic.calendar(timeZone: TimeZone(secondsFromGMT: zone * 3600)!)
        return HRVSample(recordedAt: at, value: value, clock: HRVDiagnosticsLogic.stamp(at, calendar: cal))
    }

    func testClockAcrossMidnightAndOffsetChanges() throws {
        let local = [sample(-1, zone: 5), sample(1, zone: -7), sample(35000, zone: 5), sample(38600, zone: 4)]
        XCTAssertEqual(local[2].clock, local[3].clock)
        let days = HRVCloudDay.pending(local, excluding: [])
        XCTAssertEqual(days.count, 2)
        XCTAssertEqual(days[0].offsets_min, [-420, 300, 240])
        let restored = try days.flatMap { try $0.measurements() }
        let result = HRVHistoryLogic.merge([], restored, now: midnight, fromCloud: true)
        XCTAssertEqual(result, local)
        XCTAssertEqual(HRVHistoryLogic.merge(result, [], now: midnight), local)
    }

    func testWireFieldsAndInvalidArrays() throws {
        let batch = HRVCloudDay.pending([sample(10), sample(20, value: 0), sample(30, value: 255)], excluding: [])
        let data = try JSONEncoder().encode(XCTUnwrap(batch.first))
        let json = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        XCTAssertEqual(Set(json.keys), ["day", "seconds_utc", "offsets_min", "values_ms"])
        var day = try JSONDecoder().decode(HRVCloudDay.self, from: data)
        XCTAssertEqual(try day.measurements(), [sample(10)])
        day.offsets_min = []
        XCTAssertThrowsError(try day.measurements())
    }

    func testStableKeyAndProtectedAccountFiles() throws {
        let files = HRVHistoryFiles(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: files.root) }
        let key = HRVHistoryFiles.cloudKey(account: "first", device: "ab:cd:ef")
        XCTAssertEqual(key, HRVHistoryFiles.cloudKey(account: "FIRST", device: "AB-CD-EF"))
        XCTAssertNotEqual(key, HRVHistoryFiles.cloudKey(account: "second", device: "ab:cd:ef"))
        XCTAssertTrue(files.saveCloudHistory([sample(10)], account: "first", key: key))
        XCTAssertEqual(files.lastCloudDevice(account: "first"), key)
        XCTAssertEqual(files.load(account: "first", deviceKey: key), [sample(10)])
        XCTAssertTrue(files.load(account: "second", deviceKey: key).isEmpty)
        XCTAssertNil(files.lastCloudDevice(account: "second"))
        files.remove(account: "first")
        XCTAssertNil(files.lastCloudDevice(account: "first"))
        XCTAssertTrue(files.load(account: "first", deviceKey: key).isEmpty)
    }

    func testSDKHistoryCannotFollowAnAccountHandover() throws {
        let files = HRVHistoryFiles(root: FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString))
        defer { try? FileManager.default.removeItem(at: files.root) }
        let switchAt = midnight.addingTimeInterval(100)
        XCTAssertEqual(files.sdkImportStart(account: "one", device: "aa:bb", now: midnight), .distantPast)
        XCTAssertEqual(files.sdkImportStart(account: "two", device: "AA-BB", now: switchAt), switchAt)
        let restarted = HRVHistoryFiles(root: files.root)
        let later = switchAt.addingTimeInterval(200)
        XCTAssertEqual(restarted.sdkImportStart(account: "two", device: "aabb", now: later), switchAt)
        XCTAssertEqual(restarted.sdkImportStart(account: "one", device: "aa:bb", now: later), later)
    }

    @MainActor
    func testRestorePartialOverlapAndOnlyUploadMissingPoints() async throws {
        let api = HRVTestTransport()
        let original = (0..<144).map { sample($0 * 600) }
        api.remote = HRVCloudDay.pending(original, excluding: [])
        var local = Array(original.prefix(20))
        let session = HRVCloudSync(scope: scope)
        func run() async throws {
            try await session.sync(using: api, current: { local }, accept: {
                local = HRVHistoryLogic.merge(local, $0, now: midnight, fromCloud: true)
            })
        }
        try await run()
        XCTAssertEqual(local, original)
        XCTAssertTrue(api.batches.isEmpty)
        local.append(sample(86401))
        try await run()
        try await run()
        XCTAssertEqual(api.reads, 1)
        XCTAssertEqual(api.batches, [HRVCloudDay.pending([sample(86401)], excluding: [])])
    }

    @MainActor
    func testOfflineRestartAndRestoreOnAnotherPhone() async throws {
        let api = HRVTestTransport()
        let local = (0..<35).map { sample($0 * 86400) }
        let session = HRVCloudSync(scope: scope)
        api.offline = true
        do {
            try await session.sync(using: api, current: { local }, accept: { _ in XCTFail() })
            XCTFail("Expected no connection")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .notConnectedToInternet)
        }
        api.offline = false
        api.duringWrite = { api.offline = true }
        do {
            try await session.sync(using: api, current: { local }, accept: { _ in })
            XCTFail("Expected interrupted write")
        } catch is URLError {}
        api.offline = false
        api.batches = []
        try await HRVCloudSync(scope: scope).sync(using: api, current: { local }, accept: { _ in })
        XCTAssertEqual(api.batches.map(\.count), [32, 3])
        api.remote = api.batches.flatMap { $0 }
        api.batches = []
        var restored: [HRVSample] = []
        try await HRVCloudSync(scope: scope).sync(using: api, current: { restored }, accept: {
            restored = HRVHistoryLogic.merge(restored, $0, now: midnight, fromCloud: true)
        })
        XCTAssertEqual(restored, local)
        XCTAssertTrue(api.batches.isEmpty)
    }

    @MainActor
    func testRestartAfterServerCommitWithLostResponseOnlySendsNewPoint() async throws {
        let api = HRVTestTransport()
        var local = [sample(10), sample(20)]
        api.duringWrite = {
            // The transaction committed before the phone lost its connection.
            api.remote = try XCTUnwrap(api.batches.first)
            throw URLError(.networkConnectionLost)
        }
        do {
            try await HRVCloudSync(scope: scope).sync(using: api, current: { local }, accept: { _ in })
            XCTFail("Expected a lost acknowledgement")
        } catch let error as URLError {
            XCTAssertEqual(error.code, .networkConnectionLost)
        }
        local.append(sample(30))
        let restarted = HRVCloudSync(scope: scope)
        for _ in 0..<2 {
            try await restarted.sync(using: api, current: { local }, accept: {
                local = HRVHistoryLogic.merge(local, $0, now: midnight, fromCloud: true)
            })
        }
        XCTAssertEqual(api.batches.map { $0[0].seconds_utc }, [[10, 20], [30]])
        XCTAssertEqual(local, [sample(10), sample(20), sample(30)])
    }

    @MainActor
    func testConcurrentRequestDrainsNewSamplesWithoutReplayingBatch() async throws {
        let api = HRVTestTransport()
        let session = HRVCloudSync(scope: scope)
        var local = [sample(10)]
        api.duringWrite = {
            local.append(self.sample(20))
            try await session.sync(using: api, current: { local }, accept: { _ in XCTFail() })
            XCTAssertEqual(api.batches.count, 1)
        }
        try await session.sync(using: api, current: { local }, accept: { _ in })
        XCTAssertEqual(api.batches.map { $0[0].seconds_utc }, [[10], [20]])
    }

    @MainActor
    func testAccountSwitchDropsLateResponseAndStopsNextBatch() async throws {
        let api = HRVTestTransport()
        let session = HRVCloudSync(scope: scope)
        var active = scope
        let local = (0..<34).map { sample($0 * 86400) }
        api.duringWrite = { active = HRVCloudScope(account: "other", deviceKey: "watch") }
        try await session.sync(using: api, current: { active == self.scope ? local : nil }, accept: {
            XCTAssertTrue($0.isEmpty)
        })
        XCTAssertEqual(api.batches.count, 1)
    }
}
#endif
