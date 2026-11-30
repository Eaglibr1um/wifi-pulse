import Foundation

/// Result of Apple's `networkQuality -c`.
struct SpeedTestResult: Sendable, Equatable {
    var downloadBitsPerSecond: Double
    var uploadBitsPerSecond: Double
    /// Round-trip time when the line is idle.
    var idleLatencyMs: Double?
    /// Round-trips per minute under load. Higher = snappier.
    var responsivenessRPM: Double?
    /// Per-direction responsiveness (round trips per minute while downloading / uploading).
    var downloadRPM: Double? = nil
    var uploadRPM: Double? = nil
    var interfaceName: String?
    var date: Date

    /// Latency while the line is saturated, derived from RPM (60 000 ms / RPM).
    var loadedLatencyMs: Double? {
        guard let rpm = responsivenessRPM, rpm > 0 else { return nil }
        return 60_000 / rpm
    }

    /// Extra delay that appears when the connection is busy.
    var bufferbloatMs: Double? {
        guard let loaded = loadedLatencyMs, let idle = idleLatencyMs else { return nil }
        return max(0, loaded - idle)
    }

    var bufferbloatGrade: Grade? { bufferbloatMs.map(Grading.bufferbloat) }
}

/// A nearby network found by an on-demand scan.
struct ScannedNetwork: Sendable, Identifiable, Equatable {
    var id: String { bssid ?? "\(ssid ?? "hidden")-\(channel)-\(rssi)" }
    var ssid: String?
    var bssid: String?
    var rssi: Int
    var channel: Int
    var band: Band
    var widthMHz: Int
    var isCurrent: Bool

    var displayName: String { ssid?.isEmpty == false ? ssid! : "Hidden network" }
}
