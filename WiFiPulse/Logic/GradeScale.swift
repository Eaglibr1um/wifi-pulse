import Foundation

/// A four-band grading scale for one metric. This is the single source of truth for every
/// threshold in the app: grading, insights and the explainer cards all read from here.
struct GradeScale: Sendable, Equatable {
    /// Unit shown in labels ("ms", "Mbps", "dBm"…).
    let unit: String
    /// `true` for speeds/signal (bigger is better), `false` for delays.
    let higherIsBetter: Bool
    /// Band boundaries. Higher-is-better: value ≥ bound. Lower-is-better: excellent is strictly
    /// below `excellent`, good/fair are ≤ their bound.
    let excellent: Double
    let good: Double
    let fair: Double

    func grade(_ value: Double) -> Grade {
        if higherIsBetter {
            if value >= excellent { return .excellent }
            if value >= good { return .good }
            if value >= fair { return .fair }
            return .poor
        }
        if value < excellent { return .excellent }
        if value <= good { return .good }
        if value <= fair { return .fair }
        return .poor
    }

    /// Human-readable range for each grade, best first: "< 20 ms", "20–50 ms"…
    var bands: [(grade: Grade, range: String)] {
        let e = Self.format(excellent), g = Self.format(good), f = Self.format(fair)
        let u = unit.isEmpty ? "" : " \(unit)"
        if higherIsBetter {
            return [(.excellent, "≥ \(e)\(u)"), (.good, "\(g) to \(e)\(u)"),
                    (.fair, "\(f) to \(g)\(u)"), (.poor, "< \(f)\(u)")]
        }
        return [(.excellent, "< \(e)\(u)"), (.good, "\(e) to \(g)\(u)"),
                (.fair, "\(g) to \(f)\(u)"), (.poor, "> \(f)\(u)")]
    }

    private static func format(_ v: Double) -> String {
        v.rounded() == v ? String(Int(v)) : v.formatted(.number.precision(.fractionLength(1)))
    }

    // MARK: The scales

    /// How loud the router sounds.
    static let rssi = GradeScale(unit: "dBm", higherIsBetter: true, excellent: -50, good: -60, fair: -70)
    /// Signal-to-noise ratio.
    static let snr = GradeScale(unit: "dB", higherIsBetter: true, excellent: 40, good: 25, fair: 15)
    /// Round trip to your router (the Wi-Fi hop only).
    static let routerPing = GradeScale(unit: "ms", higherIsBetter: false, excellent: 5, good: 15, fair: 40)
    /// Round trip to a server on the internet.
    static let internetPing = GradeScale(unit: "ms", higherIsBetter: false, excellent: 20, good: 50, fair: 100)
    /// Variation between consecutive pings.
    static let jitter = GradeScale(unit: "ms", higherIsBetter: false, excellent: 3, good: 10, fair: 30)
    /// Extra delay under load (loaded − idle).
    static let bufferbloat = GradeScale(unit: "ms", higherIsBetter: false, excellent: 30, good: 60, fair: 200)
    /// Delay to the test server while idle.
    static let idleLatency = GradeScale(unit: "ms", higherIsBetter: false, excellent: 20, good: 50, fair: 100)
    /// Delay while the line is saturated.
    static let loadedLatency = GradeScale(unit: "ms", higherIsBetter: false, excellent: 50, good: 100, fair: 250)
    /// Round trips per minute under load (Apple's networkQuality).
    static let responsiveness = GradeScale(unit: "RPM", higherIsBetter: true, excellent: 1000, good: 400, fair: 200)
    /// Download speed: 4K streaming for a household ≈ 100 Mbps, HD ≈ 25.
    static let download = GradeScale(unit: "Mbps", higherIsBetter: true, excellent: 100, good: 25, fair: 10)
    /// Upload speed: video calls need ≈ 3–10 Mbps, cloud backups benefit from 50+.
    static let upload = GradeScale(unit: "Mbps", higherIsBetter: true, excellent: 50, good: 10, fair: 3)
}
