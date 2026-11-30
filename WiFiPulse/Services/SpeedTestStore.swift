import Foundation
import Observation
import os

/// One saved speed test, with where/how it was taken so tests from different places compare.
struct SavedSpeedTest: Codable, Sendable, Identifiable, Equatable {
    var id = UUID()
    var date: Date
    /// User-editable label: "Home", "Office", "Café on 5th"… Defaults to the network name.
    var place: String
    var network: String?
    var band: String?
    var channel: Int?
    var rssi: Int?
    var downloadMbps: Double
    var uploadMbps: Double
    var idleLatencyMs: Double?
    var loadedLatencyMs: Double?
    var downloadRPM: Double?
    var uploadRPM: Double?
    var bufferbloatMs: Double?

    init(result: SpeedTestResult, snapshot: WiFiSnapshot?) {
        date = result.date
        network = snapshot?.ssid
        place = snapshot?.ssid ?? ""
        band = snapshot?.band?.label
        channel = snapshot?.channel
        rssi = snapshot?.isConnected == true ? snapshot?.rssi : nil
        downloadMbps = result.downloadBitsPerSecond / 1_000_000
        uploadMbps = result.uploadBitsPerSecond / 1_000_000
        idleLatencyMs = result.idleLatencyMs
        loadedLatencyMs = result.loadedLatencyMs
        downloadRPM = result.downloadRPM
        uploadRPM = result.uploadRPM
        bufferbloatMs = result.bufferbloatMs
    }

    var displayPlace: String { place.trimmingCharacters(in: .whitespaces).isEmpty ? "Unlabelled" : place }
}

/// Saved tests live in one small JSON file inside the app's sandbox container:
/// `~/Library/Containers/<bundle id>/Data/Library/Application Support/WiFiPulse/speed-tests.json`.
/// Written atomically, capped at `limit` entries (≈ 3 MB), so it can't grow without bound.
@MainActor
@Observable
final class SpeedTestStore {
    static let limit = 10_000
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "WiFiPulse", category: "store")

    private(set) var tests: [SavedSpeedTest] = []   // newest first
    @ObservationIgnored let fileURL: URL

    private struct FileFormat: Codable {
        var version = 1
        var tests: [SavedSpeedTest]
    }

    init(fileURL: URL = SpeedTestStore.defaultURL) {
        self.fileURL = fileURL
        load()
    }

    static var defaultURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("WiFiPulse", isDirectory: true).appendingPathComponent("speed-tests.json")
    }

    func add(_ test: SavedSpeedTest) {
        tests.insert(test, at: 0)
        if tests.count > Self.limit { tests.removeLast(tests.count - Self.limit) }
        save()
    }

    func rename(_ id: SavedSpeedTest.ID, to place: String) {
        guard let i = tests.firstIndex(where: { $0.id == id }) else { return }
        let cleaned = String(place.prefix(60))
        guard tests[i].place != cleaned else { return }
        tests[i].place = cleaned
        save()
    }

    func delete(_ id: SavedSpeedTest.ID) {
        tests.removeAll { $0.id == id }
        save()
    }

    func delete(_ ids: [SavedSpeedTest.ID]) {
        let set = Set(ids)
        tests.removeAll { set.contains($0.id) }
        save()
    }

    func deleteAll() {
        tests.removeAll()
        save()
    }

    /// Averages per place, for comparing locations.
    struct PlaceSummary: Identifiable, Equatable {
        var id: String { place }
        let place: String
        let count: Int
        let downloadMbps: Double
        let uploadMbps: Double
        let loadedLatencyMs: Double?
        let lastDate: Date
    }

    var placeSummaries: [PlaceSummary] {
        Dictionary(grouping: tests, by: \.displayPlace).map { place, group in
            let loaded = group.compactMap(\.loadedLatencyMs)
            return PlaceSummary(place: place, count: group.count,
                                downloadMbps: group.map(\.downloadMbps).reduce(0, +) / Double(group.count),
                                uploadMbps: group.map(\.uploadMbps).reduce(0, +) / Double(group.count),
                                loadedLatencyMs: loaded.isEmpty ? nil : loaded.reduce(0, +) / Double(loaded.count),
                                lastDate: group.map(\.date).max() ?? .distantPast)
        }
        .sorted { $0.lastDate > $1.lastDate }
    }

    // MARK: Persistence

    private func load() {
        guard let data = try? Data(contentsOf: fileURL) else { return }
        do {
            let decoded = try Self.decoder.decode(FileFormat.self, from: data)
            tests = Array(decoded.tests.prefix(Self.limit))
        } catch {
            // Never crash or overwrite on a bad file: keep it aside and start fresh.
            Self.log.error("Saved tests unreadable, moved aside: \(String(describing: error), privacy: .public)")
            let aside = fileURL.deletingPathExtension().appendingPathExtension("unreadable.json")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: fileURL, to: aside)
        }
    }

    private func save() {
        do {
            try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
            let data = try Self.encoder.encode(FileFormat(tests: tests))
            try data.write(to: fileURL, options: [.atomic])
        } catch {
            Self.log.error("Couldn't save tests: \(String(describing: error), privacy: .public)")
        }
    }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        e.dateEncodingStrategy = .iso8601
        return e
    }()

    private static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    // MARK: CSV export

    func csv() -> String { Self.csv(tests) }

    nonisolated static func csv(_ tests: [SavedSpeedTest]) -> String {
        let header = ["Date", "Place", "Network", "Band", "Channel", "Signal (dBm)", "Download (Mbps)", "Upload (Mbps)",
                      "Idle latency (ms)", "Loaded latency (ms)", "Download RPM", "Upload RPM", "Bufferbloat (ms)"]
        let iso = ISO8601DateFormatter()
        func n(_ v: Double?) -> String { v.map { String(format: "%.1f", $0) } ?? "" }
        let rows = tests.map { t in
            [iso.string(from: t.date), t.place, t.network ?? "", t.band ?? "", t.channel.map(String.init) ?? "",
             t.rssi.map(String.init) ?? "", n(t.downloadMbps), n(t.uploadMbps), n(t.idleLatencyMs),
             n(t.loadedLatencyMs), n(t.downloadRPM), n(t.uploadRPM), n(t.bufferbloatMs)]
        }
        return ([header] + rows).map { $0.map(csvField).joined(separator: ",") }.joined(separator: "\n") + "\n"
    }

    /// Quotes a CSV field and neutralises spreadsheet formulas. A network name like
    /// `=HYPERLINK(...)` is attacker-controlled (anyone can name their Wi-Fi that), so text that
    /// starts with = + - @ is prefixed with an apostrophe to keep it from running as a formula.
    nonisolated static func csvField(_ value: String) -> String {
        var v = value
        let looksNumeric = Double(v) != nil
        if !looksNumeric, let first = v.first, "=+-@\t\r".contains(first) { v = "'" + v }
        if v.contains(where: { $0 == "," || $0 == "\"" || $0 == "\n" || $0 == "\r" }) {
            v = "\"" + v.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return v
    }
}

#if DEBUG
extension SpeedTestStore {
    static func sample() -> SpeedTestStore {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("wifipulse-sample-\(UUID().uuidString).json")
        let store = SpeedTestStore(fileURL: url)
        let rows: [(String, String, Double, Double, Double, Double, Double, Double)] = [
            // place, network, down, up, idle ms, download RPM, upload RPM, days ago (newest first)
            ("Studio", "Northside Studio", 412, 356, 9, 1450, 1180, 0.01),
            ("Home", "Lantern Home 5G", 175, 174, 13, 634, 215, 0.4),
            ("Café", "Corner Café Guest", 38, 9, 31, 310, 140, 1.2),
            ("Studio", "Northside Studio", 398, 341, 10, 1390, 1120, 2),
            ("Co-working", "Harbor Workspace", 268, 92, 14, 980, 610, 2.5),
            ("Home", "Lantern Home 5G", 168, 171, 14, 590, 230, 3),
            ("Library", "City Library Free", 24, 12, 42, 260, 190, 4),
            ("Hotel", "Bayview Hotel", 61, 18, 27, 420, 205, 6),
            ("Co-working", "Harbor Workspace", 281, 88, 13, 1010, 640, 7),
        ]
        for (place, net, d, u, idle, dr, ur, daysAgo) in rows.reversed() {
            var snap = WiFiSnapshot.preview
            snap.ssid = net
            let r = SpeedTestResult(downloadBitsPerSecond: d * 1e6, uploadBitsPerSecond: u * 1e6, idleLatencyMs: idle,
                                    responsivenessRPM: min(dr, ur), downloadRPM: dr, uploadRPM: ur, interfaceName: "en0",
                                    date: .now.addingTimeInterval(-daysAgo * 86_400))
            var t = SavedSpeedTest(result: r, snapshot: snap)
            t.place = place
            store.add(t)
        }
        return store
    }
}
#endif
