import Foundation

/// A 0–100 rating of one speed test, and the leaderboard built from many.
///
/// Each metric is mapped to 0…1 on a *log* curve between a "worst useful" and "best you'd notice"
/// value, because people feel ratios, not differences: 10 → 100 Mbps is a huge upgrade, 400 → 490
/// barely registers; 30 → 60 ms of lag is noticeable, 400 → 430 isn't. The weighted mean of the
/// metrics that were measured becomes the score.
enum WiFiScore {
    struct Factor: Sendable {
        let name: String
        let weight: Double
        let worst: Double
        let best: Double
    }

    static let download = Factor(name: "Download", weight: 0.30, worst: 5, best: 500)
    static let upload = Factor(name: "Upload", weight: 0.20, worst: 2, best: 300)
    static let loadedLatency = Factor(name: "Lag under load", weight: 0.20, worst: 600, best: 30)
    static let bufferbloat = Factor(name: "Bufferbloat", weight: 0.15, worst: 500, best: 10)
    static let idleLatency = Factor(name: "Idle delay", weight: 0.15, worst: 150, best: 8)

    static let factors = [download, upload, loadedLatency, bufferbloat, idleLatency]

    /// 0…1 on a log scale between `worst` and `best` (works for both directions).
    static func normalised(_ value: Double, _ f: Factor) -> Double {
        let lv = log(max(value, 0.001)), lw = log(f.worst), lb = log(f.best)
        return min(max((lv - lw) / (lb - lw), 0), 1)
    }

    /// 0–100. Missing metrics are left out and the remaining weights rescale.
    static func score(_ t: SavedSpeedTest) -> Double {
        let parts: [(Factor, Double?)] = [
            (download, t.downloadMbps), (upload, t.uploadMbps), (loadedLatency, t.loadedLatencyMs),
            // Bufferbloat can be ~0; offset so the log curve stays defined and "no bloat" scores 1.
            (bufferbloat, t.bufferbloatMs.map { $0 + 10 }), (idleLatency, t.idleLatencyMs),
        ]
        let present = parts.compactMap { f, v in v.map { (f, $0) } }
        let totalWeight = present.reduce(0) { $0 + $1.0.weight }
        guard totalWeight > 0 else { return 0 }
        let sum = present.reduce(0) { $0 + $1.0.weight * normalised($1.1, $1.0) }
        return (sum / totalWeight * 100).rounded()
    }

    static func median(_ values: [Double]) -> Double? {
        let v = values.sorted()
        guard !v.isEmpty else { return nil }
        return v.count.isMultiple(of: 2) ? (v[v.count / 2 - 1] + v[v.count / 2]) / 2 : v[v.count / 2]
    }
}

/// One network's row on the leaderboard: its tests aggregated by median, so a single unlucky
/// run (someone streaming in the next room) doesn't sink an otherwise good network.
struct NetworkStanding: Identifiable, Sendable, Equatable {
    let id: String
    let name: String
    let places: [String]
    let testIDs: [SavedSpeedTest.ID]
    let count: Int
    let score: Double
    let downloadMbps: Double
    let uploadMbps: Double
    let loadedLatencyMs: Double?
    let idleLatencyMs: Double?
    let bestDownloadMbps: Double
    let lastTested: Date

    var grade: Grade { GradeScale.score.grade(score) }

    /// The test's network name if macOS revealed it, else the place label.
    static func key(for t: SavedSpeedTest) -> String {
        if let n = t.network, !n.isEmpty { return n }
        return t.displayPlace
    }

    static func standings(from tests: [SavedSpeedTest]) -> [NetworkStanding] {
        Dictionary(grouping: tests, by: key).map { name, group in
            NetworkStanding(
                id: name, name: name,
                places: Array(Set(group.map(\.displayPlace).filter { $0 != name && $0 != "Unlabelled" })).sorted(),
                testIDs: group.map(\.id),
                count: group.count,
                score: WiFiScore.median(group.map(WiFiScore.score)) ?? 0,
                downloadMbps: WiFiScore.median(group.map(\.downloadMbps)) ?? 0,
                uploadMbps: WiFiScore.median(group.map(\.uploadMbps)) ?? 0,
                loadedLatencyMs: WiFiScore.median(group.compactMap(\.loadedLatencyMs)),
                idleLatencyMs: WiFiScore.median(group.compactMap(\.idleLatencyMs)),
                bestDownloadMbps: group.map(\.downloadMbps).max() ?? 0,
                lastTested: group.map(\.date).max() ?? .distantPast)
        }
        .sorted { $0.score != $1.score ? $0.score > $1.score : $0.lastTested > $1.lastTested }
    }

    /// Plain-English strengths for the champion card.
    var strengths: [String] {
        var out: [String] = []
        if GradeScale.download.grade(downloadMbps) == .excellent { out.append("fast downloads") }
        if GradeScale.upload.grade(uploadMbps) == .excellent { out.append("fast uploads") }
        if let l = loadedLatencyMs, GradeScale.loadedLatency.grade(l) >= .good { out.append("low lag when busy") }
        if let i = idleLatencyMs, GradeScale.idleLatency.grade(i) == .excellent { out.append("snappy response") }
        return out
    }
}

/// Leaderboard sort orders.
enum LeaderboardSort: String, CaseIterable, Identifiable, Sendable {
    case score, latest, download, upload, name

    var id: String { rawValue }

    var title: String {
        switch self {
        case .score: "Best"
        case .latest: "Latest"
        case .download: "Download"
        case .upload: "Upload"
        case .name: "Name"
        }
    }

    func sorted(_ s: [NetworkStanding]) -> [NetworkStanding] {
        switch self {
        case .score: s.sorted { $0.score != $1.score ? $0.score > $1.score : $0.lastTested > $1.lastTested }
        case .latest: s.sorted { $0.lastTested > $1.lastTested }
        case .download: s.sorted { $0.downloadMbps > $1.downloadMbps }
        case .upload: s.sorted { $0.uploadMbps > $1.uploadMbps }
        case .name: s.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }
}

extension GradeScale {
    /// The 0–100 Wi-Fi score.
    static let score = GradeScale(unit: "", higherIsBetter: true, excellent: 80, good: 60, fair: 40)
}
