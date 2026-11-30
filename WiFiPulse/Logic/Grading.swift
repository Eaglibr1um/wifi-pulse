import Foundation

/// Four-step health grade. Ordered so `min()` gives the weakest link.
enum Grade: Int, Sendable, Comparable, CaseIterable {
    case poor = 0, fair, good, excellent

    static func < (lhs: Grade, rhs: Grade) -> Bool { lhs.rawValue < rhs.rawValue }

    var label: String {
        switch self {
        case .excellent: "Excellent"
        case .good: "Good"
        case .fair: "Fair"
        case .poor: "Poor"
        }
    }

    /// 0…1, used to drive gauge fills and colour interpolation.
    var fraction: Double { Double(rawValue + 1) / 4 }

    /// Symbol so that colour is never the only signal.
    var symbol: String {
        switch self {
        case .excellent: "checkmark.seal.fill"
        case .good: "checkmark.circle.fill"
        case .fair: "exclamationmark.circle.fill"
        case .poor: "xmark.octagon.fill"
        }
    }
}

enum Metric: String, Sendable, CaseIterable {
    case signal, snr, routerPing, jitter
}

enum Grading {
    // All thresholds live in `GradeScale` so they're easy to tune and shared with the UI.
    static func rssi(_ dBm: Int) -> Grade { GradeScale.rssi.grade(Double(dBm)) }
    static func snr(_ dB: Int) -> Grade { GradeScale.snr.grade(Double(dB)) }
    static func routerPing(_ ms: Double) -> Grade { GradeScale.routerPing.grade(ms) }
    static func jitter(_ ms: Double) -> Grade { GradeScale.jitter.grade(ms) }
    static func bufferbloat(_ ms: Double) -> Grade { GradeScale.bufferbloat.grade(ms) }

    /// Overall grade = the worst relevant metric, with that metric named as the reason.
    static func overall(snapshot: WiFiSnapshot, latency: LatencyStats) -> OverallGrade {
        var graded: [(Metric, Grade)] = [
            (.signal, rssi(snapshot.rssi)),
            (.snr, snr(snapshot.snr)),
        ]
        if let p = latency.routerMs { graded.append((.routerPing, routerPing(p))) }
        if let j = latency.routerJitterMs { graded.append((.jitter, jitter(j))) }

        // Stable: the first metric in priority order wins ties.
        let worst = graded.min { $0.1 < $1.1 }!
        return OverallGrade(grade: worst.1, limitingMetric: worst.0,
                            reason: reason(worst.0, worst.1, snapshot: snapshot, latency: latency))
    }

    private static func reason(_ metric: Metric, _ grade: Grade, snapshot: WiFiSnapshot, latency: LatencyStats) -> String {
        if grade >= .good {
            let signal = rssi(snapshot.rssi) == .excellent ? "Strong signal" : "Solid signal"
            let air = snr(snapshot.snr) == .excellent ? "quiet airwaves" : "clear enough airwaves"
            if let p = latency.routerMs, routerPing(p) == .excellent {
                return "\(signal), \(air), snappy router"
            }
            return "\(signal), \(air)"
        }
        switch metric {
        case .signal:
            return grade == .poor ? "Weak signal: you're far from the router or behind walls"
                                  : "Signal is getting faint: moving closer would help"
        case .snr:
            return "Lots of radio noise is drowning out your router"
        case .routerPing:
            return "Your router is slow to answer: it may be busy or overloaded"
        case .jitter:
            return "Delay to your router keeps jumping: calls and games may stutter"
        }
    }
}

struct OverallGrade: Sendable, Equatable {
    var grade: Grade
    var limitingMetric: Metric
    var reason: String
}
