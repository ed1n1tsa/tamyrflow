#if TAMYRFLOW_BETA
import Foundation

enum MetricDetailFormat {
    static var locale: Locale { Locale(identifier: LanguageStoreBootstrap.code) }

    static func number(_ value: Double?, kind: MetricDetailKind) -> String {
        guard let value else { return "—" }
        switch kind {
        case .temperature:
            let formatter = NumberFormatter()
            formatter.locale = locale
            formatter.minimumFractionDigits = 1
            formatter.maximumFractionDigits = 1
            return formatter.string(from: NSNumber(value: value)) ?? String(format: "%.1f", value)
        case .steps:
            return Int(value.rounded()).formatted(.number.locale(locale))
        default:
            return "\(Int(value.rounded()))"
        }
    }

    static func unit(_ kind: MetricDetailKind) -> String {
        switch kind {
        case .pulse: return L10n.Pulse.bpmUnit
        case .spo2: return L10n.MetricDetail.percent
        case .temperature: return L10n.Indicators.unit(for: .temperature)
        case .bloodPressure: return L10n.Indicators.unit(for: .bloodPressure)
        case .hrv: return L10n.HRV.unit
        case .steps: return L10n.Indicators.unit(for: .steps)
        }
    }

    static func pair(_ sample: MetricSample) -> String {
        guard let secondary = sample.secondary else { return number(sample.value, kind: .bloodPressure) }
        return "\(Int(sample.value.rounded()))/\(Int(secondary.rounded()))"
    }

    static func valueWithUnit(_ sample: MetricSample?, kind: MetricDetailKind) -> String {
        guard let sample else { return "—" }
        if kind == .bloodPressure { return "\(pair(sample)) \(unit(kind))" }
        return "\(number(sample.value, kind: kind)) \(unit(kind))"
    }

    static func clock(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.dateFormat = "HH:mm"
        return formatter.string(from: date)
    }

    static func dayTitle(_ date: Date, today: Date, calendar: Calendar) -> String {
        if calendar.isDate(date, inSameDayAs: today) {
            return "\(L10n.Pulse.today), \(dayMonth(date))"
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: today)),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return "\(L10n.Pulse.yesterday), \(dayMonth(date))"
        }
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("d MMMM yyyy")
        return formatter.string(from: date)
    }

    static func rangeTitle(start: Date, end: Date) -> String {
        let formatter = DateIntervalFormatter()
        formatter.locale = locale
        formatter.dateTemplate = "d MMMM"
        return formatter.string(from: start, to: end)
    }

    static func monthTitle(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("LLLL yyyy")
        return formatter.string(from: date)
    }

    static func historyDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("d MMMM yyyy")
        return formatter.string(from: date)
    }

    static func dayMonth(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("d MMMM")
        return formatter.string(from: date)
    }

    static func weekday(_ date: Date) -> String {
        PulseFormatters.weekdayShort(date)
    }

    static func axisLabel(_ value: Double, kind: MetricDetailKind) -> String {
        if kind == .temperature { return number(value, kind: kind) }
        if kind == .spo2 { return "\(Int(value.rounded()))%" }
        if kind == .steps { return Int(value.rounded()).formatted(.number.locale(locale)) }
        return "\(Int(value.rounded()))"
    }
}
#endif
