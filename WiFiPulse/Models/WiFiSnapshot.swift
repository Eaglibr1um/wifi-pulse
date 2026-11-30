import Foundation

/// Radio band the Mac is using.
enum Band: Int, Sendable, CaseIterable, Identifiable, Comparable {
    case ghz2 = 1, ghz5 = 2, ghz6 = 3

    var id: Int { rawValue }

    var label: String {
        switch self {
        case .ghz2: "2.4 GHz"
        case .ghz5: "5 GHz"
        case .ghz6: "6 GHz"
        }
    }

    var shortLabel: String {
        switch self {
        case .ghz2: "2.4"
        case .ghz5: "5"
        case .ghz6: "6"
        }
    }

    static func < (lhs: Band, rhs: Band) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Wi-Fi generation, shown in plain language ("Wi-Fi 6") instead of 802.11 letters.
enum PHYMode: Int, Sendable {
    case a = 1, b, g, n, ac, ax, be

    func generation(on band: Band?) -> String {
        switch self {
        case .be: "Wi-Fi 7"
        case .ax: band == .ghz6 ? "Wi-Fi 6E" : "Wi-Fi 6"
        case .ac: "Wi-Fi 5"
        case .n: "Wi-Fi 4"
        case .g: "Wi-Fi 3"
        case .a: "Wi-Fi 2"
        case .b: "Wi-Fi 1"
        }
    }

    var technicalName: String {
        switch self {
        case .a: "802.11a"
        case .b: "802.11b"
        case .g: "802.11g"
        case .n: "802.11n"
        case .ac: "802.11ac"
        case .ax: "802.11ax"
        case .be: "802.11be"
        }
    }
}

/// Simplified security family.
enum SecurityKind: Sendable, Equatable {
    case open, owe, wep, wpa, wpa2, wpa3, wpa3Transition, enterprise, unknown

    var label: String {
        switch self {
        case .open: "None (open)"
        case .owe: "Enhanced Open"
        case .wep: "WEP (obsolete)"
        case .wpa: "WPA"
        case .wpa2: "WPA2"
        case .wpa3: "WPA3"
        case .wpa3Transition: "WPA2/WPA3"
        case .enterprise: "Enterprise"
        case .unknown: "Unknown"
        }
    }

    /// `false` for networks where nearby people could read unencrypted traffic.
    var isEncrypted: Bool {
        switch self {
        case .open, .wep: false
        default: true
        }
    }
}

/// One reading of the Wi-Fi interface. Plain value type: safe to pass across actors.
struct WiFiSnapshot: Sendable, Equatable {
    var interfaceName: String
    var isPoweredOn: Bool
    var ssid: String?
    var bssid: String?
    var rssi: Int
    var noise: Int
    var channel: Int?
    var band: Band?
    var widthMHz: Int?
    var phyMode: PHYMode?
    var txRateMbps: Double
    var security: SecurityKind
    var countryCode: String?
    var supports6GHz: Bool
    var timestamp: Date

    /// Equality ignores `timestamp`, so an unchanged reading doesn't invalidate any view.
    static func == (a: WiFiSnapshot, b: WiFiSnapshot) -> Bool {
        a.interfaceName == b.interfaceName && a.isPoweredOn == b.isPoweredOn && a.ssid == b.ssid && a.bssid == b.bssid
            && a.rssi == b.rssi && a.noise == b.noise && a.channel == b.channel && a.band == b.band
            && a.widthMHz == b.widthMHz && a.phyMode == b.phyMode && a.txRateMbps == b.txRateMbps
            && a.security == b.security && a.countryCode == b.countryCode && a.supports6GHz == b.supports6GHz
    }

    /// Connected means we have a live channel and a real signal reading.
    var isConnected: Bool { isPoweredOn && channel != nil && rssi != 0 }

    var snr: Int { rssi - noise }

    var generation: String? { phyMode?.generation(on: band) }

    var isDFS: Bool {
        guard band == .ghz5, let channel else { return false }
        return ChannelMath.isDFS(channel)
    }
}

extension WiFiSnapshot {
    /// Sample data for previews and tests.
    static let preview = WiFiSnapshot(
        interfaceName: "en0", isPoweredOn: true, ssid: "Northside Studio", bssid: "a4:2b:b0:11:22:33",
        rssi: -42, noise: -97, channel: 132, band: .ghz5, widthMHz: 40, phyMode: .ax,
        txRateMbps: 271, security: .open, countryCode: "SG", supports6GHz: true, timestamp: .now
    )
}

/// What the Wi-Fi interface is doing, for designed empty states.
enum WiFiStatus: Equatable, Sendable {
    case noInterface
    case poweredOff
    case disconnected
    case connected
}
