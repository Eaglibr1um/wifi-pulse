import Foundation

/// A "what's wrong and what to do" card.
struct Insight: Sendable, Identifiable, Equatable {
    enum Severity: Int, Sendable, Comparable {
        case info = 0, tip, warning, critical
        static func < (l: Severity, r: Severity) -> Bool { l.rawValue < r.rawValue }
    }

    enum ID: String, Sendable {
        case openNetwork, routerDelay, ispDelay, narrowChannel, dfs, closeEnoughFor5, lowLinkRate,
             frequentRoams, vpn, sixGHzCapable
    }

    let id: ID
    let severity: Severity
    let symbol: String
    let title: String
    let detail: String
}

/// Everything the rules need. Plain data so the engine is a pure function.
struct InsightContext: Sendable {
    var snapshot: WiFiSnapshot
    var latency: LatencyStats
    var vpnActive: Bool
    var roamsLast10Min: Int
    var disconnectsLast10Min: Int
}

enum InsightEngine {
    static let maxShown = 3

    /// Runs every rule, ranks by impact, and returns at most `maxShown`.
    static func insights(for c: InsightContext) -> [Insight] {
        let s = c.snapshot
        var out: [Insight] = []

        if !s.security.isEncrypted {
            out.append(Insight(
                id: .openNetwork, severity: .critical, symbol: "lock.open.trianglebadge.exclamationmark",
                title: "This network isn't encrypted",
                detail: "People nearby could see any traffic that isn't already encrypted. Use a VPN, or if this is your router, turn on a WPA3 or WPA2 password."))
        }

        let signalGood = Grading.rssi(s.rssi) >= .good
        let routerBad = c.latency.routerMs.map { Grading.routerPing($0) <= .fair } ?? false
        let routerJittery = c.latency.routerJitterMs.map { Grading.jitter($0) <= .fair } ?? false

        if signalGood && (routerBad || routerJittery) {
            out.append(Insight(
                id: .routerDelay, severity: .warning, symbol: "wifi.router",
                title: "Delay starts at your router",
                detail: "Your signal is good, but the router is slow or inconsistent to reply. The airwaves are probably busy, or the router is overloaded. Restarting it often helps."))
        } else if let router = c.latency.routerMs, let internet = c.latency.internetMs,
                  Grading.routerPing(router) >= .good, internet - router > 60 {
            out.append(Insight(
                id: .ispDelay, severity: .warning, symbol: "globe",
                title: "Your Wi-Fi is fine; the delay is further out",
                detail: "Your router answers quickly, but the internet takes \(Int(internet.rounded())) ms. That points to your internet provider, not your Wi-Fi."))
        }

        if c.roamsLast10Min + c.disconnectsLast10Min >= 3 {
            let n = c.roamsLast10Min + c.disconnectsLast10Min
            out.append(Insight(
                id: .frequentRoams, severity: .warning, symbol: "arrow.triangle.swap",
                title: "Your connection keeps switching",
                detail: "Your Mac switched access points or dropped \(n) times in 10 minutes. If your router has \"band steering\" or \"smart connect\", try turning it off."))
        }

        if signalGood, let width = s.widthMHz, width <= 40, s.band == .ghz5 || s.band == .ghz6 {
            out.append(Insight(
                id: .narrowChannel, severity: .tip, symbol: "arrow.left.and.right",
                title: "Your router is using a narrow channel",
                detail: "You're on a \(width) MHz lane. Switching the router to 80 MHz could roughly \(width == 20 ? "quadruple" : "double") your link speed."))
        }

        if signalGood, s.txRateMbps > 0, s.txRateMbps < 100, s.band != .ghz2 {
            out.append(Insight(
                id: .lowLinkRate, severity: .tip, symbol: "tortoise",
                title: "Strong signal, but a slow link",
                detail: "Your Mac and router agreed on only \(Int(s.txRateMbps)) Mbps. That usually means interference, or the router is set to an older Wi-Fi mode."))
        }

        if s.band == .ghz2, Grading.rssi(s.rssi) >= .good {
            out.append(Insight(
                id: .closeEnoughFor5, severity: .tip, symbol: "antenna.radiowaves.left.and.right",
                title: "You're close enough for a faster band",
                detail: "You're on 2.4 GHz with a good signal. If your router offers 5 GHz or 6 GHz, it will be much faster at this distance."))
        }

        if s.isDFS {
            out.append(Insight(
                id: .dfs, severity: .info, symbol: "dot.radiowaves.up.forward",
                title: "Channel \(s.channel ?? 0) is shared with radar",
                detail: "Routers must leave this channel if they detect radar, so you may see a rare sudden dropout. A channel such as 36–48 or 149–165 avoids that."))
        }

        if c.vpnActive {
            out.append(Insight(
                id: .vpn, severity: .info, symbol: "lock.shield",
                title: "A VPN is on",
                detail: "Your speeds and internet pings go through the VPN, so they reflect the VPN as well as your Wi-Fi."))
        }

        if s.supports6GHz, s.band != .ghz6 {
            out.append(Insight(
                id: .sixGHzCapable, severity: .info, symbol: "sparkles",
                title: "Your Mac supports 6 GHz",
                detail: "A Wi-Fi 6E or Wi-Fi 7 router would give you a clean, uncrowded band."))
        }

        // Stable sort by severity: rules are written in impact order within a severity.
        let ranked = out.enumerated()
            .sorted { $0.element.severity != $1.element.severity ? $0.element.severity > $1.element.severity : $0.offset < $1.offset }
            .map(\.element)
        return Array(ranked.prefix(maxShown))
    }
}
