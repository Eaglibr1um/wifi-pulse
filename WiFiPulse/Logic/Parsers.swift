import Foundation

/// Parses the JSON from `networkQuality -c`.
enum NetworkQualityParser {
    private struct Raw: Decodable {
        let dl_throughput: Double?
        let ul_throughput: Double?
        let base_rtt: Double?
        let responsiveness: Double?
        let dl_responsiveness: Double?
        let ul_responsiveness: Double?
        let interface_name: String?
        let error_code: Int?
    }

    enum ParseError: Error, Equatable {
        case invalidJSON
        case missingThroughput
        case toolError(Int)
        case implausible
    }

    /// Rejects NaN, infinities, negatives and absurd magnitudes, so a corrupted or hostile output
    /// can't push nonsense into the UI or arithmetic.
    private static func sane(_ v: Double?, max: Double) -> Double? {
        guard let v, v.isFinite, v >= 0, v <= max else { return nil }
        return v
    }

    static func parse(_ data: Data, date: Date = .now) throws -> SpeedTestResult {
        // The tool can print warnings before the JSON object; start at the first brace.
        let json: Data
        if let start = data.firstIndex(of: UInt8(ascii: "{")) { json = data[start...] } else { throw ParseError.invalidJSON }

        let raw: Raw
        do { raw = try JSONDecoder().decode(Raw.self, from: json) } catch { throw ParseError.invalidJSON }
        if let code = raw.error_code, code != 0 { throw ParseError.toolError(code) }
        guard raw.dl_throughput != nil, raw.ul_throughput != nil else { throw ParseError.missingThroughput }
        let tbps = 1e13   // 10 Tbps: anything above is not a real measurement
        guard let dl = sane(raw.dl_throughput, max: tbps), let ul = sane(raw.ul_throughput, max: tbps) else {
            throw ParseError.implausible
        }
        let rpmMax = 1e6, rttMax = 60_000.0
        let dlRPM = sane(raw.dl_responsiveness, max: rpmMax), ulRPM = sane(raw.ul_responsiveness, max: rpmMax)

        return SpeedTestResult(downloadBitsPerSecond: dl, uploadBitsPerSecond: ul,
                               idleLatencyMs: sane(raw.base_rtt, max: rttMax),
                               // Sequential runs (-s) report each direction separately and no overall
                               // figure. Use the worse direction: that's the lag you feel when busy.
                               responsivenessRPM: sane(raw.responsiveness, max: rpmMax) ?? [dlRPM, ulRPM].compactMap { $0 }.min(),
                               downloadRPM: dlRPM, uploadRPM: ulRPM,
                               interfaceName: raw.interface_name.map { String($0.prefix(16)) }, date: date)
    }
}

/// Byte-counter arithmetic.
enum CounterMath {
    /// Bytes transferred between two readings. A counter going backwards means the interface
    /// was reset (or, for 32-bit counters, wrapped) — we report 0 rather than a huge spike.
    static func delta(previous: UInt64, current: UInt64) -> UInt64 {
        current >= previous ? current - previous : 0
    }

    /// Rate in bytes per second; guards against a zero/negative interval.
    static func rate(bytes: UInt64, over seconds: Double) -> Double {
        seconds > 0.05 ? Double(bytes) / seconds : 0
    }
}
