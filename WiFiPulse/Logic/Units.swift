import Foundation

/// How throughput is shown. Stored in `@AppStorage`.
enum SpeedUnit: String, Sendable, CaseIterable, Identifiable {
    case megabits = "Mbps"
    case megabytes = "MB/s"

    var id: String { rawValue }

    var toggled: SpeedUnit { self == .megabits ? .megabytes : .megabits }
}

struct FormattedSpeed: Equatable, Sendable {
    /// The number to animate (`numericText(value:)`).
    var value: Double
    var text: String
    var unit: String
}

enum SpeedFormatter {
    /// Formats a bytes-per-second figure: three significant digits, auto-scaling to K/G.
    static func format(bytesPerSecond: Double, unit: SpeedUnit) -> FormattedSpeed {
        let bps = max(0, bytesPerSecond)
        switch unit {
        case .megabits:
            let mbit = bps * 8 / 1_000_000
            if mbit >= 1000 { return make(mbit / 1000, "Gbps") }
            if mbit < 0.1 && mbit > 0 { return make(bps * 8 / 1000, "Kbps") }
            return make(mbit, "Mbps")
        case .megabytes:
            let mb = bps / 1_000_000
            if mb >= 1000 { return make(mb / 1000, "GB/s") }
            if mb < 0.1 && mb > 0 { return make(bps / 1000, "KB/s") }
            return make(mb, "MB/s")
        }
    }

    static func format(bitsPerSecond: Double, unit: SpeedUnit) -> FormattedSpeed {
        format(bytesPerSecond: bitsPerSecond / 8, unit: unit)
    }

    private static func make(_ v: Double, _ unit: String) -> FormattedSpeed {
        let decimals = v < 10 ? 1 : 0
        let rounded = decimals == 1 ? (v * 10).rounded() / 10 : v.rounded()
        return FormattedSpeed(value: rounded, text: rounded.formatted(.number.precision(.fractionLength(decimals))), unit: unit)
    }
}

extension Double {
    /// "12 ms" / "3.4 ms" — milliseconds with sensible precision.
    var msText: String {
        self < 10 ? "\(formatted(.number.precision(.fractionLength(1)))) ms" : "\(Int(rounded())) ms"
    }
}
