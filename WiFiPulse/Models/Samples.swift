import Foundation

/// Throughput over one sampling interval, in bytes per second.
struct ThroughputSample: Sendable, Identifiable, Equatable {
    let id: Int
    let date: Date
    let downBytesPerSecond: Double
    let upBytesPerSecond: Double
}

/// One round of pings (router + internet). `nil` means the ping timed out or failed.
struct LatencySample: Sendable, Identifiable, Equatable {
    let id: Int
    let date: Date
    let routerMs: Double?
    let internetMs: Double?
}

/// Rolling summary of the recent latency samples.
struct LatencyStats: Sendable, Equatable {
    var routerMs: Double?
    var routerJitterMs: Double?
    var routerLoss: Double
    var internetMs: Double?
    var internetJitterMs: Double?
    var internetLoss: Double

    static let empty = LatencyStats(routerMs: nil, routerJitterMs: nil, routerLoss: 0,
                                    internetMs: nil, internetJitterMs: nil, internetLoss: 0)

    /// Builds stats from the most recent samples (oldest first).
    init(samples: some Collection<LatencySample>) {
        let router = samples.map(\.routerMs)
        let internet = samples.map(\.internetMs)
        self.init(routerMs: Self.median(router), routerJitterMs: Self.jitter(router),
                  routerLoss: Self.loss(router),
                  internetMs: Self.median(internet), internetJitterMs: Self.jitter(internet),
                  internetLoss: Self.loss(internet))
    }

    init(routerMs: Double?, routerJitterMs: Double?, routerLoss: Double,
         internetMs: Double?, internetJitterMs: Double?, internetLoss: Double) {
        self.routerMs = routerMs
        self.routerJitterMs = routerJitterMs
        self.routerLoss = routerLoss
        self.internetMs = internetMs
        self.internetJitterMs = internetJitterMs
        self.internetLoss = internetLoss
    }

    /// Median is robust to a single slow packet; better than a mean for a 1-packet-per-2s probe.
    static func median(_ values: [Double?]) -> Double? {
        let v = values.compactMap { $0 }.sorted()
        guard !v.isEmpty else { return nil }
        let mid = v.count / 2
        return v.count.isMultiple(of: 2) ? (v[mid - 1] + v[mid]) / 2 : v[mid]
    }

    /// Jitter = mean absolute difference between consecutive successful pings (RFC 3550 idea).
    static func jitter(_ values: [Double?]) -> Double? {
        let v = values.compactMap { $0 }
        guard v.count >= 2 else { return nil }
        let diffs = zip(v, v.dropFirst()).map { abs($1 - $0) }
        return diffs.reduce(0, +) / Double(diffs.count)
    }

    static func loss(_ values: [Double?]) -> Double {
        guard !values.isEmpty else { return 0 }
        return Double(values.filter { $0 == nil }.count) / Double(values.count)
    }
}

/// A point on the session history chart.
struct HistoryPoint: Sendable, Identifiable, Equatable {
    let id: Int
    let date: Date
    let rssi: Int?
    let downBytesPerSecond: Double
    let upBytesPerSecond: Double
}
