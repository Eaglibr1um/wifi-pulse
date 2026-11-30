import CoreWLAN
import Foundation

/// Read-only access to the Wi-Fi interface through CoreWLAN. Never changes any setting.
@MainActor
final class WiFiService {
    private let client = CWWiFiClient.shared()
    private var cachedSupportedChannels: [Band: Set<Int>]?

    private var interface: CWInterface? { client.interface() }

    var interfaceName: String? { interface?.interfaceName }

    static func status(of snapshot: WiFiSnapshot?) -> WiFiStatus {
        guard let snapshot else { return .noInterface }
        guard snapshot.isPoweredOn else { return .poweredOff }
        return snapshot.isConnected ? .connected : .disconnected
    }

    /// Reads the interface off the main actor: each CoreWLAN getter is a synchronous XPC round
    /// trip to the Wi-Fi daemon, and a dozen of them a second shouldn't block UI frames.
    nonisolated static func readSnapshot(supports6GHz: Bool) async -> WiFiSnapshot? {
        guard let iface = CWWiFiClient.shared().interface() else { return nil }
        let date = Date.now
        let channel = iface.wlanChannel()
        return WiFiSnapshot(
            interfaceName: iface.interfaceName ?? "en0",
            isPoweredOn: iface.powerOn(),
            ssid: iface.ssid(),
            bssid: iface.bssid(),
            rssi: iface.rssiValue(),
            noise: iface.noiseMeasurement(),
            channel: channel.map { $0.channelNumber },
            band: channel.flatMap { Band(rawValue: $0.channelBand.rawValue) },
            widthMHz: channel.flatMap { Self.widthMHz($0.channelWidth) },
            phyMode: PHYMode(rawValue: iface.activePHYMode().rawValue),
            txRateMbps: iface.transmitRate(),
            security: Self.security(iface.security()),
            countryCode: iface.countryCode(),
            supports6GHz: supports6GHz,
            timestamp: date
        )
    }

    /// Channels this Mac may legally use here, per band (respects the country code).
    func supportedChannels() -> [Band: Set<Int>] {
        if let cachedSupportedChannels { return cachedSupportedChannels }
        var result: [Band: Set<Int>] = [:]
        for ch in interface?.supportedWLANChannels() ?? [] {
            guard let band = Band(rawValue: ch.channelBand.rawValue) else { continue }
            result[band, default: []].insert(ch.channelNumber)
        }
        if !result.isEmpty { cachedSupportedChannels = result }
        return result
    }

    /// Streams CoreWLAN change events until the calling task is cancelled, then stops monitoring.
    func monitorEvents(_ onEvent: @MainActor () -> Void) async {
        let (stream, continuation) = AsyncStream.makeStream(of: Void.self, bufferingPolicy: .bufferingNewest(1))
        let monitor = WiFiEventMonitor(continuation)
        client.delegate = monitor
        for type in [CWEventType.linkDidChange, .bssidDidChange, .ssidDidChange, .powerDidChange, .modeDidChange] {
            try? client.startMonitoringEvent(with: type)
        }
        defer {
            try? client.stopMonitoringAllEvents()
            client.delegate = nil
        }
        for await _ in stream { onEvent() }
        withExtendedLifetime(monitor) {}   // CoreWLAN holds its delegate weakly
    }

    // MARK: Mapping

    nonisolated private static func widthMHz(_ width: CWChannelWidth) -> Int? {
        switch width {
        case .width20MHz: 20
        case .width40MHz: 40
        case .width80MHz: 80
        case .width160MHz: 160
        default: nil
        }
    }

    nonisolated static func security(_ s: CWSecurity) -> SecurityKind {
        switch s {
        case .none: .open
        case .WEP, .dynamicWEP: .wep
        case .wpaPersonal, .wpaPersonalMixed: .wpa
        case .wpa2Personal, .personal: .wpa2
        case .wpa3Personal: .wpa3
        case .wpa3Transition: .wpa3Transition
        case .wpaEnterprise, .wpaEnterpriseMixed, .wpa2Enterprise, .enterprise, .wpa3Enterprise: .enterprise
        case .OWE, .oweTransition: .owe
        default: .unknown
        }
    }
}

/// CoreWLAN calls these on its own queue; we just poke the stream so the main actor resamples.
private final class WiFiEventMonitor: NSObject, CWEventDelegate, Sendable {
    private let continuation: AsyncStream<Void>.Continuation
    init(_ continuation: AsyncStream<Void>.Continuation) { self.continuation = continuation }

    func linkDidChangeForWiFiInterface(withName interfaceName: String) { continuation.yield() }
    func bssidDidChangeForWiFiInterface(withName interfaceName: String) { continuation.yield() }
    func ssidDidChangeForWiFiInterface(withName interfaceName: String) { continuation.yield() }
    func powerStateDidChangeForWiFiInterface(withName interfaceName: String) { continuation.yield() }
    func modeDidChangeForWiFiInterface(withName interfaceName: String) { continuation.yield() }
}

/// On-demand scan for nearby networks. Blocking CoreWLAN call, so it runs off the main actor.
enum ScanService {
    static func scan() async throws -> [ScannedNetwork] {
        try await Task.detached(priority: .userInitiated) {
            guard let iface = CWWiFiClient.shared().interface() else { return [] }
            let current = iface.bssid()
            let currentSSID = iface.ssid()
            let currentChannel = iface.wlanChannel()?.channelNumber
            let currentRSSI = iface.rssiValue()
            let networks = try iface.scanForNetworks(withSSID: nil, includeHidden: true)
            var results = networks.compactMap { n -> ScannedNetwork? in
                guard let ch = n.wlanChannel, let band = Band(rawValue: ch.channelBand.rawValue) else { return nil }
                let width: Int = switch ch.channelWidth {
                case .width40MHz: 40
                case .width80MHz: 80
                case .width160MHz: 160
                default: 20
                }
                let isCurrent = (current != nil && n.bssid == current)
                    || (current == nil && currentSSID != nil && n.ssid == currentSSID && ch.channelNumber == currentChannel)
                return ScannedNetwork(ssid: n.ssid, bssid: n.bssid, rssi: n.rssiValue, channel: ch.channelNumber,
                                      band: band, widthMHz: width, isCurrent: isCurrent)
            }
            // Without Location access macOS hides every SSID and BSSID, so "which one is mine" can't
            // be matched by name. Fall back to the network on our channel with the closest signal.
            if !results.contains(where: \.isCurrent), let ch = currentChannel,
               let best = results.indices.filter({ results[$0].channel == ch })
                   .min(by: { abs(results[$0].rssi - currentRSSI) < abs(results[$1].rssi - currentRSSI) }),
               abs(results[best].rssi - currentRSSI) <= 8 {
                results[best].isCurrent = true
            }
            return results.sorted { $0.rssi > $1.rssi }
        }.value
    }
}

/// Apple's built-in speed test.
enum SpeedTestService {
    static func run() async throws -> SpeedTestResult {
        // -c: JSON output. -s: sequential, so download and upload are measured one after another.
        let data = try await ProcessRunner.run("/usr/bin/networkQuality", ["-c", "-s"])
        return try NetworkQualityParser.parse(data)
    }
}
