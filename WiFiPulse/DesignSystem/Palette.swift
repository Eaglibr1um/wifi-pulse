import SwiftUI

/// Colour roles. Grade colour is always paired with a word or symbol: never the only signal.
enum Palette {
    static let excellent = Color(red: 0.16, green: 0.80, blue: 0.69)   // mint-teal
    static let good = Color(red: 0.35, green: 0.78, blue: 0.36)        // green
    static let fair = Color(red: 0.98, green: 0.69, blue: 0.20)        // amber
    static let poor = Color(red: 0.96, green: 0.33, blue: 0.36)        // coral red

    static let download = Color(red: 0.22, green: 0.71, blue: 0.98)    // sky
    static let upload = Color(red: 0.69, green: 0.48, blue: 0.98)      // violet
    static let accent = Color(red: 0.20, green: 0.78, blue: 0.96)
    /// Deeper teal for filled controls: white text on it passes contrast.
    static let accentDeep = Color(red: 0.04, green: 0.46, blue: 0.58)

    static func grade(_ grade: Grade?) -> Color {
        switch grade {
        case .excellent: excellent
        case .good: good
        case .fair: fair
        case .poor: poor
        case nil: .secondary
        }
    }

    /// Continuous colour for a 0…1 health fraction (red → amber → green → teal).
    static func health(_ fraction: Double) -> Color {
        let stops: [Color] = [poor, fair, good, excellent]
        let f = min(max(fraction, 0), 1) * Double(stops.count - 1)
        let i = min(Int(f), stops.count - 2)
        return stops[i].mix(with: stops[i + 1], by: f - Double(i))
    }

    static let healthGradient = Gradient(colors: [poor, fair, good, excellent])
}

extension Grade {
    var color: Color { Palette.grade(self) }
}

/// Type ramp. Rounded for big numbers, monospaced digits wherever values change.
enum Typography {
    static let heroNumber = Font.system(size: 46, weight: .semibold, design: .rounded)
    static let bigNumber = Font.system(size: 32, weight: .semibold, design: .rounded)
    static let number = Font.system(size: 22, weight: .semibold, design: .rounded)
    static let gradeWord = Font.system(size: 40, weight: .bold, design: .rounded)
    static let eyebrow = Font.system(size: 11, weight: .semibold).width(.expanded)
    static let mono = Font.system(.callout, design: .monospaced)
}

extension View {
    /// Small uppercase label above a value.
    func eyebrow() -> some View {
        font(Typography.eyebrow)
            .textCase(.uppercase)
            .tracking(0.6)
            .foregroundStyle(.secondary)
    }
}
