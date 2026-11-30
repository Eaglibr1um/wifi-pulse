import Foundation
import Network
import SystemConfiguration

/// Latency probes: one in-process ICMP echo (see `ICMPPinger`), no external tools.
enum LatencyService {
    /// One packet, one second timeout. Returns the round trip in ms, or `nil` on timeout/failure.
    static func ping(_ host: String) async -> Double? {
        guard isSafeHost(host) else { return nil }
        return await ICMPPinger.ping(host)
    }

    /// A hostname or IPv4 address (the pinger is IPv4-only). Letters, digits, dots and hyphens;
    /// nothing that could read as an option or a path.
    static func isSafeHost(_ host: String) -> Bool {
        guard !host.isEmpty, host.count <= 253, !host.hasPrefix("-"), !host.hasPrefix(".") else { return false }
        return host.unicodeScalars.allSatisfy { ($0.isASCII && CharacterSet.alphanumerics.contains($0)) || ".-".unicodeScalars.contains($0) }
    }
}

/// Reads the router (gateway) address for the Wi-Fi interface from SystemConfiguration.
enum GatewayService {
    static func routerAddress(for interfaceName: String) -> String? {
        guard let store = SCDynamicStoreCreate(nil, "WiFiPulse" as CFString, nil, nil) else { return nil }

        // Prefer the service bound to the Wi-Fi interface: correct even when a VPN or Ethernet is primary.
        if let keys = SCDynamicStoreCopyKeyList(store, "State:/Network/Service/.*/IPv4" as CFString) as? [String] {
            for key in keys {
                guard let dict = SCDynamicStoreCopyValue(store, key as CFString) as? [String: Any],
                      dict["InterfaceName"] as? String == interfaceName,
                      let router = dict["Router"] as? String else { continue }
                return router
            }
        }
        if let global = SCDynamicStoreCopyValue(store, "State:/Network/Global/IPv4" as CFString) as? [String: Any],
           global["PrimaryInterface"] as? String == interfaceName {
            return global["Router"] as? String
        }
        return nil
    }
}

/// Watches the system's network path to detect an active VPN.
enum PathService {
    static func vpnUpdates() -> AsyncStream<Bool> {
        AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
            let monitor = NWPathMonitor()
            monitor.pathUpdateHandler = { path in continuation.yield(isVPN(path)) }
            continuation.onTermination = { _ in monitor.cancel() }
            monitor.start(queue: DispatchQueue(label: "WiFiPulse.path", qos: .utility))
        }
    }

    private static func isVPN(_ path: NWPath) -> Bool {
        guard let primary = path.availableInterfaces.first, primary.type == .other else { return false }
        return ["utun", "ipsec", "ppp", "tun", "tap", "wg"].contains { primary.name.hasPrefix($0) }
    }
}
