#if TAMYRFLOW_BETA
#if canImport(CryptoKit)
import CryptoKit
#endif
import Foundation

/// One HRV measurement in milliseconds, as the watch SDK computed it.
struct HRVSample: Codable, Equatable, Identifiable {
    var recordedAt: Date
    var value: Double
    /// The watch clock reading `yyyy-MM-ddTHH:mm`. Identifies the measurement after a time zone change.
    var clock: String

    var id: Date { recordedAt }

    enum CodingKeys: String, CodingKey {
        case recordedAt = "t"
        case value = "v"
        case clock = "c"
    }
}

enum HRVHistoryLogic {
    /// Twice the longest list period, so a 90-day period can be compared with the one before it.
    static let keptDays = 200
    static let nightEndHour = HRVDiagnosticsLogic.nightEndHour

    // MARK: - History

    /// Valid measurements of one read of the SDK database.
    static func samples(from summary: HRVDiagnosticsLogic.Summary, calendar: Calendar) -> [HRVSample] {
        summary.records.map {
            HRVSample(recordedAt: $0.date, value: $0.value, clock: HRVDiagnosticsLogic.stamp($0.date, calendar: calendar))
        }
    }

    /// Adds new measurements to the saved ones. A saved measurement keeps its first timestamp.
    /// Measurements missing from `incoming` stay, because the SDK drops old days.
    static func merge(_ saved: [HRVSample], _ incoming: [HRVSample], now: Date, fromCloud: Bool = false) -> [HRVSample] {
        let oldest = now.addingTimeInterval(-Double(keptDays) * 86_400)
        var byTime: [Date: HRVSample] = [:]
        var clocks = Set<String>()
        for sample in saved where sample.recordedAt >= oldest && HRVDiagnosticsLogic.validRange.contains(sample.value) {
            byTime[sample.recordedAt] = sample
            if !fromCloud { clocks.insert(sample.clock) }
        }
        for sample in incoming where sample.recordedAt >= oldest && HRVDiagnosticsLogic.validRange.contains(sample.value) {
            // Only SDK rows need wall-clock deduplication: the SDK omits offsets.
            // Cloud rows have absolute timestamps, including both occurrences of a DST hour.
            if !fromCloud && (byTime[sample.recordedAt] != nil || !clocks.insert(sample.clock).inserted) { continue }
            byTime[sample.recordedAt] = sample
        }
        return byTime.values.sorted { $0.recordedAt < $1.recordedAt }
    }

    // MARK: - Periods

    struct Window: Equatable {
        var start: Date
        /// Exclusive.
        var end: Date
        var days: Int
    }

    /// `days` calendar days ending with the day of `last`.
    static func window(days: Int, endingOn last: Date, calendar: Calendar) -> Window {
        let lastDay = calendar.startOfDay(for: last)
        let start = calendar.date(byAdding: .day, value: -(days - 1), to: lastDay) ?? lastDay
        let end = calendar.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay.addingTimeInterval(86_400)
        return Window(start: start, end: end, days: days)
    }

    static func shifted(_ window: Window, by count: Int, calendar: Calendar) -> Window {
        let start = calendar.date(byAdding: .day, value: count * window.days, to: window.start) ?? window.start
        let end = calendar.date(byAdding: .day, value: window.days, to: start) ?? start
        return Window(start: start, end: end, days: window.days)
    }

    static func samples(_ samples: [HRVSample], in window: Window) -> [HRVSample] {
        samples.filter { $0.recordedAt >= window.start && $0.recordedAt < window.end }
    }

    // MARK: - Statistics

    struct Stats: Equatable {
        var average: Double
        var minimum: Double
        var maximum: Double
        var count: Int
        var dayAverage: Double?
        var nightAverage: Double?
    }

    static func mean(_ values: [Double]) -> Double? {
        values.isEmpty ? nil : values.reduce(0, +) / Double(values.count)
    }

    static func isNight(_ date: Date, calendar: Calendar) -> Bool {
        calendar.component(.hour, from: date) < nightEndHour
    }

    static func stats(_ samples: [HRVSample], calendar: Calendar) -> Stats? {
        let values = samples.map(\.value)
        guard let average = mean(values), let minimum = values.min(), let maximum = values.max() else { return nil }
        var day: [Double] = []
        var night: [Double] = []
        for sample in samples {
            if isNight(sample.recordedAt, calendar: calendar) { night.append(sample.value) } else { day.append(sample.value) }
        }
        return Stats(average: average, minimum: minimum, maximum: maximum, count: values.count,
                     dayAverage: mean(day), nightAverage: mean(night))
    }

    struct DayAggregate: Equatable, Identifiable {
        var day: Date
        var average: Double
        var minimum: Double
        var maximum: Double
        var count: Int
        var id: Date { day }
    }

    /// One aggregate for each day that has measurements. Days without them are left out.
    static func daily(_ samples: [HRVSample], calendar: Calendar) -> [DayAggregate] {
        Dictionary(grouping: samples) { calendar.startOfDay(for: $0.recordedAt) }
            .compactMap { day, list in
                let values = list.map(\.value)
                guard let average = mean(values), let minimum = values.min(), let maximum = values.max() else { return nil }
                return DayAggregate(day: day, average: average, minimum: minimum, maximum: maximum, count: values.count)
            }
            .sorted { $0.day < $1.day }
    }

    // MARK: - List period

    struct PeriodSummary: Equatable {
        /// Mean of the daily averages, so each day with data weighs the same.
        var average: Double?
        var days: [DayAggregate]
        var changePercent: Double?
    }

    /// Days with data each period needs before the two are compared.
    static func daysNeededForChange(_ periodDays: Int) -> Int {
        min(periodDays, max(3, periodDays / 3))
    }

    static func periodSummary(_ all: [HRVSample], window: Window, calendar: Calendar) -> PeriodSummary {
        let current = daily(samples(all, in: window), calendar: calendar)
        let previous = daily(samples(all, in: shifted(window, by: -1, calendar: calendar)), calendar: calendar)
        let average = mean(current.map(\.average))
        var change: Double?
        let needed = daysNeededForChange(window.days)
        if current.count >= needed, previous.count >= needed,
           let average, let before = mean(previous.map(\.average)), before > 0 {
            change = (average - before) / before * 100
        }
        return PeriodSummary(average: average, days: current, changePercent: change)
    }

    // MARK: - Chart

    struct Point: Equatable, Identifiable {
        var date: Date
        var value: Double
        /// Measurements behind a daily average. Nil for a single measurement.
        var count: Int?
        var segment: Int
        var id: Date { date }
    }

    /// Longest gap the line is drawn across. Longer gaps stay empty.
    static func gapLimit(_ dates: [Date]) -> TimeInterval {
        let usual = WatchHistoryLogic.usualInterval(dates) ?? 10
        return Double(max(usual * 3, 30)) * 60
    }

    static func points(_ samples: [HRVSample], in window: Window, calendar: Calendar) -> [Point] {
        let inside = self.samples(samples, in: window)
        var result: [Point] = []
        var segment = 0
        if window.days == 1 {
            let limit = gapLimit(inside.map(\.recordedAt))
            for sample in inside {
                if let last = result.last, sample.recordedAt.timeIntervalSince(last.date) > limit { segment += 1 }
                result.append(Point(date: sample.recordedAt, value: sample.value, count: nil, segment: segment))
            }
            return result
        }
        return dailyPoints(daily(inside, calendar: calendar), calendar: calendar)
    }

    /// The latest measurements of the six hours before the newest one.
    static func recent(_ samples: [HRVSample], limit: Int = 24) -> [HRVSample] {
        guard let last = samples.last else { return [] }
        let from = last.recordedAt.addingTimeInterval(-6 * 3600)
        return Array(samples.suffix(limit).filter { $0.recordedAt >= from })
    }

    static func recentPoints(_ samples: [HRVSample]) -> [Point] {
        let list = recent(samples)
        let limit = gapLimit(list.map(\.recordedAt))
        var result: [Point] = []
        var segment = 0
        for sample in list {
            if let last = result.last, sample.recordedAt.timeIntervalSince(last.date) > limit { segment += 1 }
            result.append(Point(date: sample.recordedAt, value: sample.value, count: nil, segment: segment))
        }
        return result
    }

    static func dailyPoints(_ days: [DayAggregate], calendar: Calendar) -> [Point] {
        var result: [Point] = []
        var segment = 0
        for day in days {
            if let last = result.last, (calendar.dateComponents([.day], from: last.date, to: day.day).day ?? 0) > 1 {
                segment += 1
            }
            result.append(Point(date: day.day, value: day.average, count: day.count, segment: segment))
        }
        return result
    }
}

/// HRV history on disk, one file per account and watch.
struct HRVHistoryFiles {
    let root: URL

    private struct File: Codable {
        var version = 1
        var samples: [HRVSample]
    }

    func load(account: String, device: String) -> [HRVSample] {
        file(account, device).map { read($0) } ?? []
    }

    private func read(_ url: URL) -> [HRVSample] {
        guard let data = try? Data(contentsOf: url),
              let file = try? JSONDecoder().decode(File.self, from: data) else { return [] }
        return file.samples
    }

    @discardableResult
    func save(_ samples: [HRVSample], account: String, device: String) -> Bool {
        guard let url = file(account, device), let data = try? JSONEncoder().encode(File(samples: samples)) else { return false }
        return write(data, to: url)
    }

    /// Digest of the watch last used by this account, so its history shows while no watch is paired.
    func lastDevice(account: String) -> String? {
        guard let folder = folder(account), let data = try? Data(contentsOf: folder.appendingPathComponent("last")) else { return nil }
        let key = String(decoding: data, as: UTF8.self)
        return key.isEmpty ? nil : key
    }

    func rememberDevice(_ device: String, account: String) {
        guard let folder = folder(account), !device.isEmpty else { return }
        let key = Self.name(device)
        guard lastDevice(account: account) != key else { return }
        _ = write(Data(key.utf8), to: folder.appendingPathComponent("last"))
    }

    func load(account: String, deviceKey: String) -> [HRVSample] {
        guard let folder = folder(account), Self.validKey(deviceKey) else { return [] }
        return read(folder.appendingPathComponent(deviceKey + ".json"))
    }

    /// The SDK address survives a change of iPhone; CoreBluetooth's peripheral UUID does not.
    static func cloudKey(account: String, device: String) -> String {
        name("hrv:v1:\(account.lowercased()):\(canonical(device))")
    }

    private static func canonical(_ device: String) -> String {
        device.uppercased().filter { !$0.isWhitespace && $0 != ":" && $0 != "-" }
    }

    /// The SDK indexes only by watch, not user. After an observed handover, don't
    /// import the previous account's cached SDK days. No measurements in this marker.
    func sdkImportStart(account: String, device: String, now: Date) -> Date? {
        struct Binding: Codable {
            let key: String
            let start: Date?
        }
        let url = root.appendingPathComponent("binding-" + Self.name(Self.canonical(device)))
        let key = Self.cloudKey(account: account, device: device)
        let start: Date?
        if FileManager.default.fileExists(atPath: url.path) {
            guard let data = try? Data(contentsOf: url),
                  let binding = try? JSONDecoder().decode(Binding.self, from: data) else { return nil }
            if binding.key == key { return binding.start ?? .distantPast }
            start = now
        } else {
            // On upgrade a different account may already have a Beta 21 file for this watch.
            let oldFile = Self.name(device) + ".json"
            let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
            start = folders.contains {
                $0.lastPathComponent != Self.name(account) &&
                    FileManager.default.fileExists(atPath: $0.appendingPathComponent(oldFile).path)
            } ? now : nil
        }
        guard let data = try? JSONEncoder().encode(Binding(key: key, start: start)),
              write(data, to: url) else { return nil }
        return start ?? .distantPast
    }

    static func validKey(_ key: String) -> Bool {
        !key.isEmpty && key.allSatisfy { $0.isASCII && $0.isHexDigit }
    }

    func lastCloudDevice(account: String) -> String? {
        guard let folder = folder(account),
              let data = try? Data(contentsOf: folder.appendingPathComponent("cloud-device")) else { return nil }
        let key = String(decoding: data, as: UTF8.self)
        return Self.validKey(key) ? key : nil
    }

    func saveCloudHistory(_ samples: [HRVSample], account: String, key: String) -> Bool {
        guard let folder = folder(account), Self.validKey(key),
              let data = try? JSONEncoder().encode(File(samples: samples)),
              write(data, to: folder.appendingPathComponent(key + ".json")) else { return false }
        return lastCloudDevice(account: account) == key ||
            write(Data(key.utf8), to: folder.appendingPathComponent("cloud-device"))
    }

    func remove(account: String) {
        guard let folder = folder(account) else { return }
        try? FileManager.default.removeItem(at: folder)
    }

    private func folder(_ account: String) -> URL? {
        account.isEmpty ? nil : root.appendingPathComponent(Self.name(account), isDirectory: true)
    }

    private func file(_ account: String, _ device: String) -> URL? {
        guard !device.isEmpty else { return nil }
        return folder(account)?.appendingPathComponent(Self.name(device) + ".json")
    }

    private func write(_ data: Data, to url: URL) -> Bool {
        let manager = FileManager.default
        do {
            try manager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            #if os(iOS)
            var folder = root
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
            try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            #else
            try data.write(to: url, options: .atomic)
            #endif
            return true
        } catch {
            return false
        }
    }

    /// A digest of the identifier, so file names reveal neither the account nor the watch.
    static func name(_ identifier: String) -> String {
        #if canImport(CryptoKit)
        SHA256.hash(data: Data(identifier.utf8)).map { String(format: "%02x", $0) }.joined()
        #else
        identifier.utf8.map { String(format: "%02x", $0) }.joined()
        #endif
    }
}
#endif
