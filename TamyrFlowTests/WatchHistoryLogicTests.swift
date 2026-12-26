import XCTest

final class WatchHistoryLogicTests: XCTestCase {
    private func le32(_ value: UInt32) -> [UInt8] {
        (0..<4).map { UInt8(truncatingIfNeeded: value >> UInt32(8 * $0)) }
    }

    private func record(_ timestamp: UInt32, _ payload: [UInt8]) -> [UInt8] {
        let fields = [0xC0, 4] + le32(timestamp) + [0xC2, UInt8(payload.count)] + payload
        return [0xB0] + le32(UInt32(fields.count)) + fields
    }

    private func group(_ type: UInt8, _ records: [UInt8]) -> [UInt8] {
        [0xA1, 5, type] + le32(UInt32(records.count)) + records
    }

    func testReadsEachGroupTypeWithItsOwnTime() {
        let bytes = group(1, record(1_000, [0, 61, 64])) + group(4, record(2_000, [97]))
            + group(5, record(3_000, [0x4A, 0x01, 0x6B, 0x01]))
            + group(0, record(4_000, [0, 0, 120, 0, 80, 0, 0, 0]))
        let reply = ManualStoreParser.parse(Data(bytes))
        XCTAssertEqual(reply.groupTypes, [1, 4, 5, 0])
        XCTAssertEqual(reply.records, [
            .init(kind: .heartRate, timestamp: 1_000, value: 64, secondary: nil),
            .init(kind: .bloodOxygen, timestamp: 2_000, value: 97, secondary: nil),
            .init(kind: .temperature, timestamp: 3_000, value: 36.3, secondary: nil),
            .init(kind: .bloodPressure, timestamp: 4_000, value: 120, secondary: 80)
        ])
        XCTAssertTrue(reply.rejected.isEmpty)
    }

    func testStressGroupIsListedButNotReadAsPressure() {
        let reply = ManualStoreParser.parse(Data(group(3, record(1_000, [42]))))
        XCTAssertEqual(reply.groupTypes, [3])
        XCTAssertTrue(reply.records.isEmpty)
    }

    func testRejectsZeroReadingsAndMissingTime() {
        let bytes = group(1, record(1_000, [0, 0]) + record(0, [70]) + record(2_000, []))
        let reply = ManualStoreParser.parse(Data(bytes))
        XCTAssertTrue(reply.records.isEmpty)
        XCTAssertEqual(reply.rejected, ["out_of_range": 1, "missing_timestamp": 1, "missing_payload": 1])
    }

    func testTruncatedReplyNeverReadsPastItsEnd() {
        let bytes = group(1, record(1_000, [64])) + group(5, record(3_000, [0x4A, 0x01, 0x6B, 0x01]))
        for length in 0...bytes.count {
            _ = ManualStoreParser.parse(Data(bytes.prefix(length)))
        }
        for index in bytes.indices {
            var broken = bytes
            broken[index] = 0xFF
            _ = ManualStoreParser.parse(Data(broken))
        }
        XCTAssertTrue(ManualStoreParser.parse(Data()).records.isEmpty)
    }

    func testHeartReadingsUsePerMinuteArraysWhenHeartValueIsAbsent() {
        let readings = WatchHistoryLogic.heartReadings(heartValue: nil, ecgs: [0, 0, 71], ppgs: [66, 0, 90, 68])
        XCTAssertEqual(readings.map(\.minute), [0, 2, 3])
        XCTAssertEqual(readings.map(\.bpm), [66, 71, 68])
        XCTAssertTrue(WatchHistoryLogic.heartReadings(heartValue: 0, ecgs: [], ppgs: [0, 0]).isEmpty)
        XCTAssertEqual(WatchHistoryLogic.heartReadings(heartValue: 72, ecgs: [], ppgs: [60]).map(\.bpm), [72])
    }

    func testOutcomeNeedsCompleteAllDataAndEveryMetric() {
        XCTAssertEqual(WatchHistoryLogic.overall(allData: .complete, metricsWithRecords: 4, metricCount: 4), .complete)
        XCTAssertEqual(WatchHistoryLogic.overall(allData: .complete, metricsWithRecords: 3, metricCount: 4), .partial)
        XCTAssertEqual(WatchHistoryLogic.overall(allData: .timeout, metricsWithRecords: 4, metricCount: 4), .partial)
        XCTAssertEqual(WatchHistoryLogic.overall(allData: nil, metricsWithRecords: 4, metricCount: 4), .partial)
        XCTAssertEqual(WatchHistoryLogic.overall(allData: .timeout, metricsWithRecords: 0, metricCount: 4), .timeout)
        XCTAssertEqual(WatchHistoryLogic.overall(allData: .failed, metricsWithRecords: 0, metricCount: 4), .failed)
    }

    func testRepeatedUploadFindsNothingMissing() {
        let base = Date(timeIntervalSince1970: 1_000_000)
        let readings = [0, 600, 1_200].map { base.addingTimeInterval($0) }
        XCTAssertEqual(WatchHistoryLogic.missing(readings, stored: []), readings)
        XCTAssertEqual(WatchHistoryLogic.missing(readings, stored: readings), [])
        XCTAssertEqual(WatchHistoryLogic.missing(readings + readings, stored: [readings[1]]), [readings[0], readings[2]])
        let shifted = readings.map { $0.addingTimeInterval(20) }
        XCTAssertEqual(WatchHistoryLogic.missing(shifted, stored: readings), [])
    }

    private func starts(_ trigger: WatchSyncTrigger, start: TimeInterval?, finish: TimeInterval?, failures: Int = 0) -> Bool {
        let now = Date()
        return WatchSyncPolicy.shouldStart(
            trigger,
            now: now,
            lastStart: start.map { now.addingTimeInterval(-$0) },
            lastFinish: finish.map { now.addingTimeInterval(-$0) },
            failures: failures
        )
    }

    func testFirstSyncStartsOnEveryTrigger() {
        for trigger in WatchSyncTrigger.allCases { XCTAssertTrue(starts(trigger, start: nil, finish: nil)) }
    }

    func testFreshDataIsNotReadAgain() {
        XCTAssertFalse(starts(.foreground, start: 60, finish: 55))
        XCTAssertTrue(starts(.foreground, start: 125, finish: 121))
        XCTAssertFalse(starts(.periodic, start: 500, finish: 495))
        XCTAssertTrue(starts(.periodic, start: 605, finish: 601))
        XCTAssertFalse(starts(.pull, start: 5, finish: 2))
        XCTAssertTrue(starts(.pull, start: 16, finish: 12))
        XCTAssertTrue(starts(.manualCheck, start: 1, finish: 1))
    }

    func testFailuresSlowDownAutomaticRetriesButNotThePull() {
        XCTAssertFalse(starts(.periodic, start: 30, finish: 9_000, failures: 1))
        XCTAssertTrue(starts(.periodic, start: 61, finish: nil, failures: 1))
        XCTAssertFalse(starts(.connected, start: 1_700, finish: nil, failures: 5))
        XCTAssertTrue(starts(.pull, start: 20, finish: nil, failures: 5))
    }

    func testClockMovedBackDoesNotBlockSync() {
        XCTAssertTrue(starts(.periodic, start: nil, finish: -7_200))
    }
}
