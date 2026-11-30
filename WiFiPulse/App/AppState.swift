import Foundation
import Observation
import os

private let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "WiFiPulse", category: "lifecycle")

/// The single source of truth for the window.
///
/// Lifecycle: `run()` is called from one `.task(id: isVisible)` on the root view.
/// SwiftUI cancels that task when the window is hidden, minimised or closed, which ends every
/// loop below, terminates child processes and stops CoreWLAN monitoring. Nothing runs otherwise.
@MainActor
@Observable
final class AppState {
    // MARK: Published state

    private(set) var status: WiFiStatus = .noInterface
    private(set) var snapshot: WiFiSnapshot?
    private(set) var throughput: [ThroughputSample] = []
    /// `true` until the first rate after a (re)start: counters need two readings.
    private(set) var throughputPending = true
    private(set) var latencySamples: [LatencySample] = []
    private(set) var latency: LatencyStats = .empty
    private(set) var routerAddress: String?
    private(set) var vpnActive = false
    private(set) var events: [NetworkEvent] = []
    private(set) var history: [HistoryPoint] = []
    private(set) var overall: OverallGrade?
    private(set) var insights: [Insight] = []
    private(set) var isSampling = false
    /// Bumped on every completed ping round: drives the hero "heartbeat".
    private(set) var pulseCount = 0
    /// Bumped when Wi-Fi (re)connects: drives the glyph bounce.
    private(set) var reconnectCount = 0
    private(set) var supportedChannels: [Band: Set<Int>] = [:]
    /// RSSI with radio noise filtered out (EMA, published only on a ≥2 dB move). Drives the
    /// gauge and glyph so ±1 dB flicker doesn't re-animate them every second.
    private(set) var displayRSSI: Int?

    /// Which page the window shows (toolbar tabs, ⌘1–⌘5).
    var section: AppSection = .dashboard

    var speedTest: SpeedTestState = .idle
    var scan: ScanState = .idle

    let location = LocationAuthorizer()
    /// Every finished speed test, kept on disk for comparing places.
    let savedTests: SpeedTestStore = {
        #if DEBUG
        // `-sampleSavedTests YES`: demo data in a throwaway file, never the real history.
        if UserDefaults.standard.bool(forKey: "sampleSavedTests") || AppState.isDemo { return SpeedTestStore.sample() }
        #endif
        return SpeedTestStore()
    }()

    /// `-demoMode YES` (Debug only): fictional data for screenshots; real sensors stay untouched.
    static let isDemo: Bool = {
        #if DEBUG
        UserDefaults.standard.bool(forKey: "demoMode")
        #else
        false
        #endif
    }()

    /// The one instance, so menu commands and debug hooks reach the same state as the window.
    private(set) static weak var current: AppState?
    static func makeShared() -> AppState {
        let state = AppState()
        current = state
        return state
    }

    enum SpeedTestState: Equatable {
        case idle
        case running(started: Date)
        case finished(SpeedTestResult)
        case failed(String)

        var isRunning: Bool { if case .running = self { true } else { false } }
    }

    enum ScanState: Equatable {
        case idle
        case scanning
        case finished([ScannedNetwork], at: Date)
        case failed(String)
    }

    // MARK: Private

    @ObservationIgnored private let wifi = WiFiService()
    @ObservationIgnored private var meter = ThroughputMeter()
    @ObservationIgnored private var sampleID = 0
    @ObservationIgnored private var speedTestTask: Task<Void, Never>?
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    /// Ping results wait here and are published on the next tick, so every on-screen change
    /// happens in one burst per second and the window can idle between bursts.
    @ObservationIgnored private var pendingLatency: [(router: Double?, internet: Double?)] = []
    @ObservationIgnored private var rssiEMA: Double?
    @ObservationIgnored private var isReadingWiFi = false

    static let chartWindow: TimeInterval = 60
    static let latencyWindow = 15          // 15 rounds × 2 s = 30 s
    static let historyLimit = 4 * 60 * 60  // 4 h at 1 Hz, in memory only (~0.5 MB)
    static let eventLimit = 500

    var latestThroughput: ThroughputSample? { throughput.last }

    var roamsLast10Min: Int { recentEvents(.roamed) }
    var disconnectsLast10Min: Int { recentEvents(.disconnected) }

    // MARK: Lifecycle

    /// Bumped by every `run()`: a cancelled run that finishes late (a quick hide/show) must not
    /// tear down the state of the run that replaced it.
    @ObservationIgnored private var runGeneration = 0
    @ObservationIgnored private var speedTestToken: UUID?

    /// Runs every sampler until the calling task is cancelled.
    func run() async {
        runGeneration += 1
        let generation = runGeneration
        log.info("Sampling resumed (window visible)")
        isSampling = true
        #if DEBUG
        if Self.isDemo {
            await runDemo()
            if generation == runGeneration { isSampling = false }
            return
        }
        #endif
        meter.reset()
        throughputPending = true
        supportedChannels = wifi.supportedChannels()
        pendingLatency.removeAll()
        // Fresh sample immediately so the UI never shows stale numbers on resume.
        await sampleWiFi()
        sampleThroughput()

        await withDiscardingTaskGroup { group in
            group.addTask { await self.tickLoop() }
            group.addTask { await self.pingLoop() }
            group.addTask { await self.wifi.monitorEvents { Task { await self.sampleWiFi() } } }
            group.addTask {
                for await vpn in PathService.vpnUpdates() { await self.setVPN(vpn) }
            }
        }

        // Cancelled: the window is hidden or closing. If a newer run has already started,
        // it owns the state now, so leave everything alone.
        guard generation == runGeneration else { return }
        speedTestTask?.cancel()
        scanTask?.cancel()
        isSampling = false
        log.info("Sampling paused (window hidden or closed)")
    }

    private func tickLoop() async {
        let clock = ContinuousClock()
        var next = clock.now
        while !Task.isCancelled {
            next += .seconds(1)
            // Tolerance lets macOS coalesce wake-ups with other timers (energy).
            try? await clock.sleep(until: next, tolerance: .milliseconds(150))
            guard !Task.isCancelled else { break }
            await sampleWiFi()
            guard !Task.isCancelled else { break }
            sampleThroughput()
            flushLatency()
            #if DEBUG
            if let s = snapshot, let t = throughput.last, t.id % 5 == 0 {
                log.debug("rssi=\(s.rssi) noise=\(s.noise) ch=\(s.channel ?? -1) w=\(s.widthMHz ?? -1) tx=\(s.txRateMbps) down=\(Int(t.downBytesPerSecond))B/s up=\(Int(t.upBytesPerSecond))B/s router=\(self.routerAddress ?? "-") rping=\(self.latency.routerMs ?? -1) iping=\(self.latency.internetMs ?? -1) grade=\(self.overall?.grade.label ?? "-") insights=\(self.insights.map(\.id.rawValue))")
            }
            #endif
        }
    }

    private func pingLoop() async {
        let clock = ContinuousClock()
        var next = clock.now
        var round = 0
        while !Task.isCancelled {
            if round % 5 == 0, let name = wifi.interfaceName {
                routerAddress = GatewayService.routerAddress(for: name)   // refresh every 10 s
            }
            round += 1
            let router = routerAddress
            let target = Self.pingTarget
            async let r = Self.ping(router)
            async let i = Self.ping(target)
            let (routerMs, internetMs) = await (r, i)
            guard !Task.isCancelled else { break }
            pendingLatency.append((routerMs, internetMs))

            next += .seconds(2)
            if next < clock.now { next = clock.now }
            try? await clock.sleep(until: next, tolerance: .milliseconds(250))
        }
    }

    private nonisolated static func ping(_ host: String?) async -> Double? {
        guard let host else { return nil }
        return await LatencyService.ping(host)
    }

    static var pingTarget: String {
        let value = UserDefaults.standard.string(forKey: SettingsKey.pingTarget) ?? SettingsKey.defaultPingTarget
        return LatencyService.isSafeHost(value) ? value : SettingsKey.defaultPingTarget
    }

    // MARK: Sampling

    private func sampleWiFi() async {
        guard !isReadingWiFi else { return }
        isReadingWiFi = true
        defer { isReadingWiFi = false }
        let supports6 = supportedChannels[.ghz6]?.isEmpty == false
        let new = await WiFiService.readSnapshot(supports6GHz: supports6)
        let newStatus = WiFiService.status(of: new)
        updateDisplayRSSI(new)
        if let new {
            let detected = EventDetector.events(from: snapshot, to: new)
            if !detected.isEmpty {
                events.insert(contentsOf: detected.reversed(), at: 0)
                if events.count > Self.eventLimit { events.removeLast(events.count - Self.eventLimit) }
                if detected.contains(where: { $0.kind == .connected || $0.kind == .roamed || $0.kind == .wifiOn }) {
                    reconnectCount += 1
                }
            }
        }
        if newStatus != status { status = newStatus }
        if new != snapshot { snapshot = new }
        recompute()
    }

    private func sampleThroughput() {
        guard let name = wifi.interfaceName, let counters = InterfaceStats.counters(for: name) else { return }
        guard let rate = meter.sample(counters, at: .now) else { return }
        sampleID += 1
        let now = Date.now
        let sample = ThroughputSample(id: sampleID, date: now, downBytesPerSecond: rate.down, upBytesPerSecond: rate.up)
        throughput.append(sample)
        let cutoff = now.addingTimeInterval(-(Self.chartWindow + 2))
        if let firstKept = throughput.firstIndex(where: { $0.date >= cutoff }), firstKept > 0 {
            throughput.removeFirst(firstKept)
        }
        throughputPending = false

        history.append(HistoryPoint(id: sampleID, date: now, rssi: snapshot?.isConnected == true ? snapshot?.rssi : nil,
                                    downBytesPerSecond: rate.down, upBytesPerSecond: rate.up))
        if history.count > Self.historyLimit { history.removeFirst(history.count - Self.historyLimit) }
    }

    private func updateDisplayRSSI(_ s: WiFiSnapshot?) {
        guard let s, s.isConnected else {
            rssiEMA = nil
            if displayRSSI != nil { displayRSSI = nil }
            return
        }
        let ema = rssiEMA.map { $0 * 0.6 + Double(s.rssi) * 0.4 } ?? Double(s.rssi)
        rssiEMA = ema
        let rounded = Int(ema.rounded())
        if let shown = displayRSSI, abs(shown - rounded) < 2 { return }
        displayRSSI = rounded
    }

    private func flushLatency() {
        guard !pendingLatency.isEmpty else { return }
        #if DEBUG
        if let p = pendingLatency.last {
            log.debug("ping router=\(p.router ?? -1, format: .fixed(precision: 1)) internet=\(p.internet ?? -1, format: .fixed(precision: 1))")
        }
        #endif
        for p in pendingLatency {
            sampleID += 1
            latencySamples.append(LatencySample(id: sampleID, date: .now, routerMs: p.router, internetMs: p.internet))
        }
        pendingLatency.removeAll()
        if latencySamples.count > Self.latencyWindow { latencySamples.removeFirst(latencySamples.count - Self.latencyWindow) }
        latency = LatencyStats(samples: latencySamples)
        pulseCount += 1
        recompute()
    }

    private func setVPN(_ active: Bool) {
        guard vpnActive != active else { return }
        vpnActive = active
        recompute()
    }

    private func recompute() {
        guard let snapshot, snapshot.isConnected else {
            if overall != nil { overall = nil }
            if !insights.isEmpty { insights = [] }
            return
        }
        let newOverall = Grading.overall(snapshot: snapshot, latency: latency)
        if newOverall != overall { overall = newOverall }
        let ctx = InsightContext(snapshot: snapshot, latency: latency, vpnActive: vpnActive,
                                 roamsLast10Min: roamsLast10Min, disconnectsLast10Min: disconnectsLast10Min)
        let newInsights = InsightEngine.insights(for: ctx)
        if newInsights != insights { insights = newInsights }
    }

    private func recentEvents(_ kind: NetworkEvent.Kind) -> Int {
        let cutoff = Date.now.addingTimeInterval(-600)
        return events.prefix { $0.date >= cutoff }.filter { $0.kind == kind }.count
    }

    // MARK: On-demand actions

    func startSpeedTest() {
        guard !speedTest.isRunning, isSampling else { return }
        #if DEBUG
        if Self.isDemo { return startDemoSpeedTest() }
        #endif
        speedTest = .running(started: .now)
        let token = UUID()
        speedTestToken = token
        speedTestTask = Task {
            do {
                let result = try await SpeedTestService.run()
                guard speedTestToken == token else { return }   // superseded by Stop or a newer test
                speedTest = .finished(result)
                savedTests.add(SavedSpeedTest(result: result, snapshot: snapshot))
                log.info("Speed test finished: down \(Int(result.downloadBitsPerSecond / 1e6)) Mbps, up \(Int(result.uploadBitsPerSecond / 1e6)) Mbps, rpm \(Int(result.responsivenessRPM ?? -1))")
            } catch is CancellationError {
                if speedTestToken == token { speedTest = .idle }
            } catch {
                guard speedTestToken == token else { return }
                log.error("Speed test failed: \(String(describing: error), privacy: .public)")
                speedTest = Task.isCancelled ? .idle : .failed("The test couldn't reach Apple's test servers. Check that you're online and try again.")
            }
        }
    }

    func cancelSpeedTest() {
        speedTestToken = nil
        speedTestTask?.cancel()
        speedTest = .idle
    }

    func startScan() {
        guard scan != .scanning else { return }
        #if DEBUG
        if Self.isDemo {
            scan = .scanning
            scanTask = Task {
                try? await Task.sleep(for: .seconds(2.2))
                if !Task.isCancelled { scan = .finished(DemoData.networks, at: .now) }
            }
            return
        }
        #endif
        scan = .scanning
        scanTask = Task {
            do {
                let start = ContinuousClock.now
                let networks = try await ScanService.scan()
                // Keep the radar sweep on screen long enough to read as a deliberate action.
                let minimum = Duration.milliseconds(1200) - (ContinuousClock.now - start)
                if minimum > .zero { try await Task.sleep(for: minimum) }
                scan = .finished(networks, at: .now)
                log.info("Scan finished: \(networks.count) networks, current marked: \(networks.contains(where: \.isCurrent))")
            } catch is CancellationError {
                scan = .idle
            } catch {
                log.error("Scan failed: \(String(describing: error), privacy: .public)")
                scan = .failed("macOS didn't return scan results. Make sure Wi-Fi is on, then try again.")
            }
        }
    }

    func clearEvents() { events.removeAll() }

    #if DEBUG
    // MARK: Demo mode (Debug only)

    /// Feeds fictional data through the same published state the real samplers use, so every
    /// view, animation and insight behaves exactly as it does with live data.
    private func runDemo() async {
        let start = Date.now.timeIntervalSinceReferenceDate
        // Offset so pre-filled history (25 min back) still has positive demo time.
        func t(_ date: Date = .now) -> Double { date.timeIntervalSinceReferenceDate - start + 5000 }

        status = .connected
        routerAddress = DemoData.router
        supportedChannels = wifi.supportedChannels()
        snapshot = DemoData.snapshot(at: t())
        updateDisplayRSSI(snapshot)
        if events.isEmpty { events = DemoData.events(now: .now) }

        // Pre-fill the charts so the very first frame looks lived-in.
        let now = Date.now
        if history.isEmpty {
            history = (0..<1500).reversed().map { ago in
                let d = now.addingTimeInterval(-Double(ago))
                let r = DemoData.throughputMbps(at: t(d))
                sampleID += 1
                return HistoryPoint(id: sampleID, date: d, rssi: DemoData.snapshot(at: t(d)).rssi,
                                    downBytesPerSecond: r.down * 125_000, upBytesPerSecond: r.up * 125_000)
            }
        }
        throughput = (0..<61).reversed().map { ago in
            let d = now.addingTimeInterval(-Double(ago))
            let r = DemoData.throughputMbps(at: t(d))
            sampleID += 1
            return ThroughputSample(id: sampleID, date: d, downBytesPerSecond: r.down * 125_000, upBytesPerSecond: r.up * 125_000)
        }
        latencySamples = (0..<Self.latencyWindow).reversed().map { k in
            let d = now.addingTimeInterval(-Double(k) * 2)
            let l = DemoData.latency(at: t(d))
            sampleID += 1
            return LatencySample(id: sampleID, date: d, routerMs: l.router, internetMs: l.internet)
        }
        latency = LatencyStats(samples: latencySamples)
        throughputPending = false
        recompute()

        let clock = ContinuousClock()
        var next = clock.now
        var tick = 0
        while !Task.isCancelled {
            next += .seconds(1)
            try? await clock.sleep(until: next, tolerance: .milliseconds(150))
            guard !Task.isCancelled else { break }
            tick += 1
            let date = Date.now
            snapshot = DemoData.snapshot(at: t(date))
            updateDisplayRSSI(snapshot)

            var r = DemoData.throughputMbps(at: t(date))
            if case .running(let started) = speedTest {          // the demo speed test saturates the line
                let e = date.timeIntervalSince(started)
                r = e < 4 ? (380 + 30 * sin(e * 3), 6) : (8, 330 + 25 * sin(e * 3))
            }
            sampleID += 1
            throughput.append(ThroughputSample(id: sampleID, date: date, downBytesPerSecond: r.down * 125_000, upBytesPerSecond: r.up * 125_000))
            if throughput.count > 62 { throughput.removeFirst(throughput.count - 62) }
            history.append(HistoryPoint(id: sampleID, date: date, rssi: snapshot?.rssi,
                                        downBytesPerSecond: r.down * 125_000, upBytesPerSecond: r.up * 125_000))

            if tick.isMultiple(of: 2) {
                let l = DemoData.latency(at: t(date))
                pendingLatency.append((l.router, l.internet))
                flushLatency()
            } else {
                recompute()
            }
        }
    }

    private func startDemoSpeedTest() {
        speedTest = .running(started: .now)
        let token = UUID()
        speedTestToken = token
        speedTestTask = Task {
            try? await Task.sleep(for: .seconds(8))
            guard !Task.isCancelled, speedTestToken == token else { return }
            var result = DemoData.speedTestResult
            result.date = .now
            speedTest = .finished(result)
            savedTests.add(SavedSpeedTest(result: result, snapshot: snapshot))
        }
    }
    #endif
}

enum SettingsKey {
    static let speedUnit = "speedUnit"
    static let pingTarget = "pingTarget"
    static let defaultPingTarget = "1.1.1.1"
}
