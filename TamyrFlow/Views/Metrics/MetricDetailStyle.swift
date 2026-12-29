#if TAMYRFLOW_BETA
import SwiftUI

enum MetricDetailStyle {
    static let backgroundTop = Color(red: 9 / 255, green: 24 / 255, blue: 50 / 255)
    static let backgroundMiddle = Color(red: 4 / 255, green: 14 / 255, blue: 35 / 255)
    static let backgroundBottom = Color(red: 2 / 255, green: 9 / 255, blue: 26 / 255)
    static let primaryText = Color.white
    static let secondaryText = Color(red: 193 / 255, green: 200 / 255, blue: 216 / 255)
    static let tertiaryText = Color(red: 142 / 255, green: 155 / 255, blue: 179 / 255)
    static let divider = Color(red: 41 / 255, green: 53 / 255, blue: 77 / 255)
    static let grid = Color(red: 97 / 255, green: 112 / 255, blue: 138 / 255).opacity(0.4)
    static let segmentBackground = Color(red: 24 / 255, green: 39 / 255, blue: 67 / 255)
    static let selectedSegment = Color(red: 61 / 255, green: 77 / 255, blue: 107 / 255)
    static let link = Color(red: 80 / 255, green: 204 / 255, blue: 255 / 255)

    static func primary(_ kind: MetricDetailKind) -> Color {
        switch kind {
        case .pulse: return Color(red: 255 / 255, green: 99 / 255, blue: 117 / 255)
        case .spo2: return Color(red: 82 / 255, green: 197 / 255, blue: 255 / 255)
        case .temperature: return Color(red: 255 / 255, green: 159 / 255, blue: 67 / 255)
        case .bloodPressure: return Color(red: 195 / 255, green: 154 / 255, blue: 255 / 255)
        case .hrv: return Color(red: 50 / 255, green: 222 / 255, blue: 190 / 255)
        case .steps: return Color(red: 46 / 255, green: 216 / 255, blue: 177 / 255)
        }
    }

    static func secondary(_ kind: MetricDetailKind) -> Color {
        switch kind {
        case .pulse: return Color(red: 255 / 255, green: 135 / 255, blue: 148 / 255)
        case .spo2: return Color(red: 128 / 255, green: 219 / 255, blue: 255 / 255)
        case .temperature: return Color(red: 255 / 255, green: 189 / 255, blue: 112 / 255)
        case .bloodPressure: return Color(red: 54 / 255, green: 226 / 255, blue: 209 / 255)
        case .hrv: return Color(red: 118 / 255, green: 243 / 255, blue: 218 / 255)
        case .steps: return Color(red: 100 / 255, green: 234 / 255, blue: 209 / 255)
        }
    }

    static var background: some View {
        ZStack(alignment: .top) {
            LinearGradient(
                colors: [backgroundTop, backgroundMiddle, backgroundBottom],
                startPoint: .top,
                endPoint: .bottom
            )
            RadialGradient(
                colors: [Color(red: 0.18, green: 0.38, blue: 0.72).opacity(0.22), .clear],
                center: .top,
                startRadius: 10,
                endRadius: 280
            )
        }
        .ignoresSafeArea()
    }
}
#endif
