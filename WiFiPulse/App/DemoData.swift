#if DEBUG
import Foundation

/// Believable, fictional data for screenshots and demos (`-demoMode YES`, Debug builds only).
/// Deterministic functions of time, so every capture looks the same, and nothing here touches
/// the real network, router or saved tests.
enum DemoData {
    static let network = "Northside Studio"
    static let router = "10.0.0.1"

    /// A strong 5 GHz Wi-Fi 6 link that breathes a little.
    static func snapshot(at t: Double) -> WiFiSnapshot {
        WiFiSnapshot(
            interfaceName: "en0", isPoweredOn: true, ssid: network, bssid: "a4:83:e7:2c:41:9b",
            rssi: -45 + Int((sin(t / 9) * 1.6).rounded()), noise: -96, channel: 36, band: .ghz5, widthMHz: 80,
            phyMode: .ax, txRateMbps: [1201, 1201, 1134, 1201][((Int(t / 7) % 4) + 4) % 4], security: .wpa3,
            countryCode: "US", supports6GHz: true, timestamp: Date(timeIntervalSinceReferenceDate: t))
    }

    /// Browsing-level background traffic with a large download every ~40 s and a few uploads.
    static func throughputMbps(at t: Double) -> (down: Double, up: Double) {
        let base = 2.2 + 1.4 * sin(t / 3.1) + 0.9 * sin(t / 1.7 + 1)
        let cycle = t.truncatingRemainder(dividingBy: 40)
        let burst = cycle > 22 && cycle < 31 ? 168 * sin((cycle - 22) / 9 * .pi) + 8 * sin(t * 1.9) : 0
        let upCycle = t.truncatingRemainder(dividingBy: 26)
        let upBurst = upCycle > 6 && upCycle < 11 ? 38 * sin((upCycle - 6) / 5 * .pi) : 0
        return (max(0.3, base + burst), max(0.1, 0.6 + 0.3 * sin(t / 2.3) + upBurst))
    }

    static func latency(at t: Double) -> (router: Double, internet: Double) {
        (2.4 + 0.5 * sin(t / 2.7) + 0.3 * sin(t * 1.3), 11.5 + 1.8 * sin(t / 4.1) + 0.9 * sin(t * 0.9))
    }

    static func events(now: Date) -> [NetworkEvent] {
        [
            NetworkEvent(date: now.addingTimeInterval(-11 * 60), kind: .channelChanged, title: "Channel changed", detail: "44 → 36"),
            NetworkEvent(date: now.addingTimeInterval(-12 * 60), kind: .roamed, title: "Roamed to another access point",
                         detail: "2c:41:9a → 2c:41:9b"),
            NetworkEvent(date: now.addingTimeInterval(-24 * 60), kind: .connected, title: "Connected",
                         detail: "\(network) · 5 GHz"),
        ]
    }

    /// A busy-but-plausible neighbourhood across all three bands.
    static let networks: [ScannedNetwork] = [
        .init(ssid: network, bssid: "a4:83:e7:2c:41:9b", rssi: -45, channel: 36, band: .ghz5, widthMHz: 80, isCurrent: true),
        .init(ssid: "Studio Guest", bssid: "a4:83:e7:2c:41:9c", rssi: -58, channel: 36, band: .ghz5, widthMHz: 80, isCurrent: false),
        .init(ssid: "Maple Loft", bssid: "3c:22:fb:10:aa:01", rssi: -71, channel: 44, band: .ghz5, widthMHz: 80, isCurrent: false),
        .init(ssid: "Harbor 5G", bssid: "f0:9f:c2:33:18:7e", rssi: -63, channel: 149, band: .ghz5, widthMHz: 80, isCurrent: false),
        .init(ssid: "Pixel Bakery", bssid: "b8:27:eb:55:02:9d", rssi: -74, channel: 157, band: .ghz5, widthMHz: 40, isCurrent: false),
        .init(ssid: "Fern & Co", bssid: "88:71:b1:0c:4e:21", rssi: -79, channel: 52, band: .ghz5, widthMHz: 40, isCurrent: false),
        .init(ssid: nil, bssid: "02:1a:11:f0:7c:33", rssi: -86, channel: 100, band: .ghz5, widthMHz: 80, isCurrent: false),
        .init(ssid: "Lantern Home", bssid: "c0:56:27:9e:31:08", rssi: -61, channel: 1, band: .ghz2, widthMHz: 20, isCurrent: false),
        .init(ssid: "Maple Loft 2.4", bssid: "3c:22:fb:10:aa:02", rssi: -69, channel: 6, band: .ghz2, widthMHz: 20, isCurrent: false),
        .init(ssid: "Harbor", bssid: "f0:9f:c2:33:18:7f", rssi: -66, channel: 6, band: .ghz2, widthMHz: 20, isCurrent: false),
        .init(ssid: "PrinterDirect-7F", bssid: "e4:70:b8:61:22:05", rssi: -73, channel: 11, band: .ghz2, widthMHz: 20, isCurrent: false),
        .init(ssid: "Garage Cam", bssid: "dc:a6:32:08:91:4c", rssi: -82, channel: 11, band: .ghz2, widthMHz: 20, isCurrent: false),
        .init(ssid: "Fern & Co 2.4", bssid: "88:71:b1:0c:4e:22", rssi: -77, channel: 1, band: .ghz2, widthMHz: 20, isCurrent: false),
        .init(ssid: "\(network) 6E", bssid: "a4:83:e7:2c:41:a0", rssi: -55, channel: 37, band: .ghz6, widthMHz: 160, isCurrent: false),
        .init(ssid: "Harbor 6E", bssid: "f0:9f:c2:33:18:80", rssi: -72, channel: 69, band: .ghz6, widthMHz: 160, isCurrent: false),
    ]

    static let speedTestResult = SpeedTestResult(
        downloadBitsPerSecond: 412e6, uploadBitsPerSecond: 356e6, idleLatencyMs: 9,
        responsivenessRPM: 1180, downloadRPM: 1450, uploadRPM: 1180, interfaceName: "en0", date: .now)
}
#endif
