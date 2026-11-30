import Foundation
import Testing
@testable import WiFiPulse

@Suite("Grading thresholds")
struct GradingTests {
    @Test(arguments: [(-42, Grade.excellent), (-50, .excellent), (-51, .good), (-60, .good),
                      (-61, .fair), (-70, .fair), (-71, .poor), (-90, .poor)])
    func rssi(_ dBm: Int, _ expected: Grade) { #expect(Grading.rssi(dBm) == expected) }

    @Test(arguments: [(55, Grade.excellent), (40, .excellent), (39, .good), (25, .good), (24, .fair), (15, .fair), (14, .poor)])
    func snr(_ dB: Int, _ expected: Grade) { #expect(Grading.snr(dB) == expected) }

    @Test(arguments: [(2.0, Grade.excellent), (5.0, .good), (15.0, .good), (15.1, .fair), (40.0, .fair), (41.0, .poor)])
    func routerPing(_ ms: Double, _ expected: Grade) { #expect(Grading.routerPing(ms) == expected) }

    @Test(arguments: [(1.0, Grade.excellent), (3.0, .good), (10.0, .good), (30.0, .fair), (31.0, .poor)])
    func jitter(_ ms: Double, _ expected: Grade) { #expect(Grading.jitter(ms) == expected) }

    @Test(arguments: [(10.0, Grade.excellent), (45.0, .good), (150.0, .fair), (250.0, .poor)])
    func bufferbloat(_ ms: Double, _ expected: Grade) { #expect(Grading.bufferbloat(ms) == expected) }

    @Test func overallIsWeakestLinkAndNamesIt() {
        var s = WiFiSnapshot.preview
        s.rssi = -42; s.noise = -97
        let latency = LatencyStats(routerMs: 60, routerJitterMs: 2, routerLoss: 0, internetMs: 70, internetJitterMs: 3, internetLoss: 0)
        let o = Grading.overall(snapshot: s, latency: latency)
        #expect(o.grade == .poor)
        #expect(o.limitingMetric == .routerPing)
    }

    @Test func overallExcellentHasFriendlyReason() {
        let latency = LatencyStats(routerMs: 2, routerJitterMs: 1, routerLoss: 0, internetMs: 8, internetJitterMs: 1, internetLoss: 0)
        let o = Grading.overall(snapshot: .preview, latency: latency)
        #expect(o.grade == .excellent)
        #expect(o.reason.hasPrefix("Strong signal, quiet airwaves"))
    }

    @Test func gradesAreOrdered() {
        #expect(Grade.poor < .fair && Grade.fair < .good && Grade.good < .excellent)
    }
}

@Suite("Insight rules")
struct InsightsTests {
    private func ctx(_ edit: (inout WiFiSnapshot) -> Void = { _ in },
                     latency: LatencyStats = .init(routerMs: 3, routerJitterMs: 1, routerLoss: 0, internetMs: 10, internetJitterMs: 1, internetLoss: 0),
                     vpn: Bool = false, roams: Int = 0) -> InsightContext {
        var s = WiFiSnapshot.preview
        s.security = .wpa3; s.channel = 36; s.widthMHz = 80; s.band = .ghz5; s.txRateMbps = 864; s.supports6GHz = false
        edit(&s)
        return InsightContext(snapshot: s, latency: latency, vpnActive: vpn, roamsLast10Min: roams, disconnectsLast10Min: 0)
    }

    private func ids(_ c: InsightContext) -> [Insight.ID] { InsightEngine.insights(for: c).map(\.id) }

    @Test func healthyNetworkHasNoInsights() { #expect(ids(ctx()).isEmpty) }

    @Test func openNetworkIsFirst() {
        let r = ids(ctx({ $0.security = .open; $0.channel = 132; $0.widthMHz = 40 }))
        #expect(r.first == .openNetwork)
        #expect(r.contains(.narrowChannel))
        #expect(r.contains(.dfs))
    }

    @Test func neverMoreThanThree() {
        let c = ctx({ $0.security = .open; $0.channel = 132; $0.widthMHz = 20; $0.txRateMbps = 50; $0.supports6GHz = true },
                    vpn: true, roams: 5)
        #expect(InsightEngine.insights(for: c).count == 3)
    }

    @Test func routerDelayWhenSignalGood() {
        let lat = LatencyStats(routerMs: 35, routerJitterMs: 20, routerLoss: 0, internetMs: 50, internetJitterMs: 20, internetLoss: 0)
        #expect(ids(ctx(latency: lat)).contains(.routerDelay))
    }

    @Test func ispDelayWhenRouterFineButInternetSlow() {
        let lat = LatencyStats(routerMs: 3, routerJitterMs: 1, routerLoss: 0, internetMs: 150, internetJitterMs: 2, internetLoss: 0)
        let r = ids(ctx(latency: lat))
        #expect(r.contains(.ispDelay))
        #expect(!r.contains(.routerDelay))
    }

    @Test func closeEnoughFor5GHz() {
        #expect(ids(ctx({ $0.band = .ghz2; $0.channel = 6; $0.widthMHz = 20; $0.txRateMbps = 144 })).contains(.closeEnoughFor5))
    }

    @Test func vpnAndSixGHz() {
        let r = ids(ctx({ $0.supports6GHz = true }, vpn: true))
        #expect(r.contains(.vpn))
        #expect(r.contains(.sixGHzCapable))
        #expect(!ids(ctx({ $0.supports6GHz = true; $0.band = .ghz6; $0.channel = 37 })).contains(.sixGHzCapable))
    }

    @Test func frequentRoams() { #expect(ids(ctx(roams: 3)).contains(.frequentRoams)) }

    @Test func lowLinkRateWithStrongSignal() { #expect(ids(ctx({ $0.txRateMbps = 54 })).contains(.lowLinkRate)) }
}

@Suite("Counters and units")
struct CounterTests {
    @Test func normalDelta() { #expect(CounterMath.delta(previous: 1_000, current: 4_000) == 3_000) }

    @Test func resetCounterGivesZeroNotSpike() { #expect(CounterMath.delta(previous: 5_000_000_000, current: 100) == 0) }

    @Test func handlesValuesAbove4GB() {
        let big: UInt64 = 6_000_000_000
        #expect(CounterMath.delta(previous: big, current: big + 1_000) == 1_000)
    }

    @Test func rateGuardsTinyInterval() {
        #expect(CounterMath.rate(bytes: 1_000, over: 0) == 0)
        #expect(CounterMath.rate(bytes: 2_000, over: 2) == 1_000)
    }

    @Test func meterNeedsTwoReadings() {
        var meter = ThroughputMeter()
        let t0 = ContinuousClock.now
        #expect(meter.sample(.init(received: 0, sent: 0), at: t0) == nil)
        let r = meter.sample(.init(received: 2_000_000, sent: 500_000), at: t0 + .seconds(2))
        #expect(r?.down == 1_000_000)
        #expect(r?.up == 250_000)
    }

    @Test func formatsMegabitsAndMegabytes() {
        // 1.55 MB/s = 12.4 Mbps
        #expect(SpeedFormatter.format(bytesPerSecond: 1_550_000, unit: .megabits) == .init(value: 12, text: "12", unit: "Mbps"))
        let mb = SpeedFormatter.format(bytesPerSecond: 1_550_000, unit: .megabytes)
        #expect(mb.unit == "MB/s" && mb.value == 1.6)
        #expect(SpeedFormatter.format(bytesPerSecond: 200_000_000, unit: .megabits).unit == "Gbps")
        #expect(SpeedFormatter.format(bytesPerSecond: 5_000, unit: .megabits).unit == "Kbps")
    }

    @Test func latencyStats() {
        let samples = [3.0, 5.0, nil, 4.0].enumerated().map { LatencySample(id: $0.offset, date: .now, routerMs: $0.element, internetMs: 10) }
        let s = LatencyStats(samples: samples)
        #expect(s.routerMs == 4)
        #expect(s.routerJitterMs == 1.5)          // |5-3|, |4-5|
        #expect(s.routerLoss == 0.25)
        #expect(s.internetJitterMs == 0)
    }
}

@Suite("Parsers")
struct ParserTests {
    @Test func icmpEchoRequestHasValidChecksum() {
        let packet = ICMPPinger.echoRequest(identifier: 0x1234, sequence: 7)
        #expect(packet[0] == 8 && packet[1] == 0)
        #expect(ICMPPinger.checksum(packet) == 0)          // a correct checksum sums to zero
    }

    @Test func icmpReplyValidation() {
        var reply = [UInt8](repeating: 0, count: 36)
        reply[0] = 0x45                                    // IPv4, 20-byte header
        reply[20] = 0                                      // echo reply
        reply[26] = 0; reply[27] = 9                       // sequence 9
        reply[24] = 0x12; reply[25] = 0x34                 // identifier 0x1234
        #expect(ICMPPinger.isEchoReply(reply[...], identifier: 0x1234, sequence: 9))
        #expect(!ICMPPinger.isEchoReply(reply[...], identifier: 0x9999, sequence: 9))   // another app's ping
        #expect(!ICMPPinger.isEchoReply(reply[...], identifier: 0x1234, sequence: 10))
        #expect(!ICMPPinger.isEchoReply(reply[0..<10], identifier: 0x1234, sequence: 9)) // truncated: no crash
        reply[0] = 0x4F                                    // header length beyond the packet
        #expect(!ICMPPinger.isEchoReply(reply[...], identifier: 0x1234, sequence: 9))
    }

    @Test func networkQualityRejectsImplausibleValues() {
        #expect(throws: NetworkQualityParser.ParseError.implausible) {
            try NetworkQualityParser.parse(Data("{\"dl_throughput\":-5,\"ul_throughput\":1}".utf8))
        }
        let r = try? NetworkQualityParser.parse(Data("{\"dl_throughput\":1,\"ul_throughput\":1,\"base_rtt\":1e99,\"dl_responsiveness\":-3}".utf8))
        #expect(r?.idleLatencyMs == nil)
        #expect(r?.downloadRPM == nil)
    }

    @Test func onlyAllowlistedToolsCanRun() async {
        await #expect(throws: ProcessRunner.NotAllowed.self) {
            _ = try await ProcessRunner.run("/bin/sh", ["-c", "echo hi"])
        }
    }

    @Test func networkQualityJSON() throws {
        let json = """
        {"base_rtt":18.5,"dl_throughput":245000000,"ul_throughput":38000000,"responsiveness":1200,
         "interface_name":"en0","start_date":"26/11/2026, 14:00:00","dl_flows":12}
        """
        let r = try NetworkQualityParser.parse(Data(json.utf8))
        #expect(r.downloadBitsPerSecond == 245_000_000)
        #expect(r.uploadBitsPerSecond == 38_000_000)
        #expect(r.idleLatencyMs == 18.5)
        #expect(r.loadedLatencyMs == 50)           // 60 000 / 1200
        #expect(r.bufferbloatMs == 31.5)
        #expect(r.bufferbloatGrade == .good)
    }

    /// macOS 27 sequential runs (-s) only report per-direction responsiveness.
    @Test func networkQualitySequentialUsesWorseDirection() throws {
        let json = """
        {"base_rtt":15.19,"dl_throughput":166813120,"ul_throughput":175066432,
         "dl_responsiveness":405.25,"ul_responsiveness":202.02,"interface_name":"en0"}
        """
        let r = try NetworkQualityParser.parse(Data(json.utf8))
        #expect(r.downloadRPM == 405.25)
        #expect(r.uploadRPM == 202.02)
        #expect(r.responsivenessRPM == 202.02)
        let loaded = try #require(r.loadedLatencyMs)
        #expect(abs(loaded - 297) < 1)                 // 60 000 / 202
        #expect(r.bufferbloatGrade == .poor)           // ≈ +282 ms
    }

    @Test func networkQualityWithLeadingWarning() throws {
        let r = try NetworkQualityParser.parse(Data("warning: something\n{\"dl_throughput\":1,\"ul_throughput\":2}".utf8))
        #expect(r.uploadBitsPerSecond == 2)
    }

    @Test func networkQualityErrors() {
        #expect(throws: NetworkQualityParser.ParseError.invalidJSON) { try NetworkQualityParser.parse(Data("nope".utf8)) }
        #expect(throws: NetworkQualityParser.ParseError.missingThroughput) { try NetworkQualityParser.parse(Data("{\"base_rtt\":3}".utf8)) }
        #expect(throws: NetworkQualityParser.ParseError.toolError(7)) { try NetworkQualityParser.parse(Data("{\"error_code\":7}".utf8)) }
    }

    @Test func hostValidation() {
        #expect(LatencyService.isSafeHost("1.1.1.1"))
        #expect(LatencyService.isSafeHost("one.one.one.one"))
        #expect(!LatencyService.isSafeHost("2606:4700::1111"))      // IPv4-only pinger
        #expect(!LatencyService.isSafeHost("../etc"))
        #expect(!LatencyService.isSafeHost("-f"))
        #expect(!LatencyService.isSafeHost("1.1.1.1; rm"))
        #expect(!LatencyService.isSafeHost(""))
    }
}

@Suite("Channel math")
struct ChannelTests {
    @Test func dfsRange() {
        #expect(ChannelMath.isDFS(132))
        #expect(!ChannelMath.isDFS(36))
        #expect(!ChannelMath.isDFS(149))
    }

    @Test(arguments: [(36, 20, 36.0), (36, 40, 38), (40, 40, 38), (44, 80, 42), (132, 40, 134), (100, 160, 114), (149, 80, 155), (157, 40, 159)])
    func fiveGHzCentre(_ primary: Int, _ width: Int, _ centre: Double) {
        #expect(ChannelMath.centerChannel(primary: primary, band: .ghz5, widthMHz: width) == centre)
    }

    @Test func sixAndTwoGHzCentre() {
        #expect(ChannelMath.centerChannel(primary: 5, band: .ghz6, widthMHz: 40) == 3)
        #expect(ChannelMath.centerChannel(primary: 37, band: .ghz6, widthMHz: 80) == 39)
        #expect(ChannelMath.centerChannel(primary: 1, band: .ghz2, widthMHz: 40) == 3)
        #expect(ChannelMath.centerChannel(primary: 11, band: .ghz2, widthMHz: 40) == 9)
    }

    @Test func quietestAvoidsCrowdedChannel() {
        let crowd = (0..<4).map { i in
            ScannedNetwork(ssid: "n\(i)", bssid: "b\(i)", rssi: -45, channel: 1, band: .ghz2, widthMHz: 20, isCurrent: false)
        } + [ScannedNetwork(ssid: "x", bssid: "x", rssi: -80, channel: 6, band: .ghz2, widthMHz: 20, isCurrent: false)]
        let q = ChannelMath.quietestChannels(band: .ghz2, networks: crowd, supported: [1, 6, 11])
        #expect(q.first?.channel == 11)
        #expect(q.last?.channel == 1)
    }

    @Test func quietestRespectsSupportedChannels() {
        let q = ChannelMath.quietestChannels(band: .ghz6, networks: [], supported: [1, 5, 9, 93, 97])
        #expect(q.allSatisfy { $0.channel <= 97 })
        #expect(!q.map(\.channel).contains(233))
    }
}

@Suite("Event detection")
struct EventTests {
    @Test func roamDetected() {
        var b = WiFiSnapshot.preview
        b.bssid = "aa:bb:cc:dd:ee:ff"
        let e = EventDetector.events(from: .preview, to: b)
        #expect(e.map(\.kind) == [.roamed])
    }

    @Test func disconnectAndReconnect() {
        var off = WiFiSnapshot.preview
        off.channel = nil; off.rssi = 0
        #expect(EventDetector.events(from: .preview, to: off).map(\.kind) == [.disconnected])
        #expect(EventDetector.events(from: off, to: .preview).map(\.kind) == [.connected])
    }

    @Test func bandChangeWinsOverChannelChange() {
        var b = WiFiSnapshot.preview
        b.band = .ghz6; b.channel = 37
        #expect(EventDetector.events(from: .preview, to: b).map(\.kind) == [.bandChanged])
    }

    @Test func noEventsWhenStable() {
        #expect(EventDetector.events(from: .preview, to: .preview).isEmpty)
        #expect(EventDetector.events(from: nil, to: .preview).isEmpty)
    }
}

@Suite("Grade scales and saved tests")
@MainActor
struct ScaleAndStoreTests {
    @Test func scalesGradeBothDirections() {
        #expect(GradeScale.loadedLatency.grade(45) == .excellent)
        #expect(GradeScale.loadedLatency.grade(279) == .poor)
        #expect(GradeScale.download.grade(175) == .excellent)
        #expect(GradeScale.download.grade(5) == .poor)
        #expect(GradeScale.responsiveness.grade(215) == .fair)
    }

    @Test func scaleBandsReadNaturally() {
        let bands = GradeScale.loadedLatency.bands.map(\.range)
        #expect(bands == ["< 50 ms", "50 to 100 ms", "100 to 250 ms", "> 250 ms"])
        #expect(GradeScale.download.bands.first?.range == "≥ 100 Mbps")
    }

    @Test func everyScaledTermHasAScale() {
        for term in [GlossaryTerm.rssi, .snr, .routerPing, .internetPing, .jitter, .bufferbloat,
                     .idleLatency, .loadedLatency, .rpm, .downloadSpeed, .uploadSpeed] {
            #expect(term.scale != nil, "\(term) should have a grade scale")
        }
    }

    @Test func csvNeutralisesFormulasAndQuotes() {
        #expect(SpeedTestStore.csvField("=HYPERLINK(\"x\")") == "\"'=HYPERLINK(\"\"x\"\")\"")
        #expect(SpeedTestStore.csvField("@cmd") == "'@cmd")
        #expect(SpeedTestStore.csvField("-12.5") == "-12.5")          // real numbers untouched
        #expect(SpeedTestStore.csvField("Home, upstairs") == "\"Home, upstairs\"")
    }

    @Test func storePersistsRenamesAndCaps() throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathComponent("tests.json")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

        let result = SpeedTestResult(downloadBitsPerSecond: 175e6, uploadBitsPerSecond: 174e6, idleLatencyMs: 13,
                                     responsivenessRPM: 215, downloadRPM: 634, uploadRPM: 215, interfaceName: "en0", date: .now)
        let store = SpeedTestStore(fileURL: url)
        store.add(SavedSpeedTest(result: result, snapshot: .preview))
        store.rename(store.tests[0].id, to: "Office")

        let reloaded = SpeedTestStore(fileURL: url)
        #expect(reloaded.tests.count == 1)
        #expect(reloaded.tests[0].place == "Office")
        #expect(reloaded.tests[0].downloadMbps == 175)

        for _ in 0..<(SpeedTestStore.limit + 5) { reloaded.add(SavedSpeedTest(result: result, snapshot: nil)) }
        #expect(reloaded.tests.count == SpeedTestStore.limit)
    }

    @Test func corruptFileIsSetAsideNotFatal() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = dir.appendingPathComponent("tests.json")
        try Data("not json".utf8).write(to: url)
        let store = SpeedTestStore(fileURL: url)
        #expect(store.tests.isEmpty)
        #expect(FileManager.default.fileExists(atPath: dir.appendingPathComponent("tests.unreadable.json").path))
    }
}

@Suite("Wi-Fi score and leaderboard")
struct LeaderboardTests {
    private func test(_ net: String?, down: Double, up: Double, idle: Double?, dlRPM: Double?, ulRPM: Double?,
                      daysAgo: Double = 0, place: String = "") -> SavedSpeedTest {
        var snap = WiFiSnapshot.preview
        snap.ssid = net
        let r = SpeedTestResult(downloadBitsPerSecond: down * 1e6, uploadBitsPerSecond: up * 1e6, idleLatencyMs: idle,
                                responsivenessRPM: [dlRPM, ulRPM].compactMap { $0 }.min(), downloadRPM: dlRPM, uploadRPM: ulRPM,
                                interfaceName: "en0", date: .now.addingTimeInterval(-daysAgo * 86_400))
        var t = SavedSpeedTest(result: r, snapshot: snap)
        if !place.isEmpty { t.place = place }
        return t
    }

    @Test func scoreRewardsBetterConnections() {
        let great = WiFiScore.score(test("A", down: 500, up: 300, idle: 8, dlRPM: 2000, ulRPM: 2000))
        let yours = WiFiScore.score(test("B", down: 175, up: 174, idle: 13, dlRPM: 634, ulRPM: 215))
        let poor = WiFiScore.score(test("C", down: 6, up: 2, idle: 140, dlRPM: 100, ulRPM: 100))
        #expect(great >= 95)
        #expect(poor <= 10)
        #expect(great > yours && yours > poor)
        #expect((0...100).contains(yours))
    }

    @Test func missingMetricsReweightInsteadOfZeroing() {
        let onlySpeed = WiFiScore.score(test("A", down: 500, up: 300, idle: nil, dlRPM: nil, ulRPM: nil))
        #expect(onlySpeed == 100)
    }

    @Test func standingsGroupByNetworkAndUseMedian() {
        let tests = [
            test("Home", down: 170, up: 170, idle: 13, dlRPM: 600, ulRPM: 220),
            test("Home", down: 175, up: 174, idle: 13, dlRPM: 634, ulRPM: 215),
            test("Home", down: 5, up: 2, idle: 140, dlRPM: 90, ulRPM: 90),          // one unlucky run
            test("Office", down: 420, up: 380, idle: 9, dlRPM: 1450, ulRPM: 1210, daysAgo: 1),
            test(nil, down: 38, up: 9, idle: 31, dlRPM: 310, ulRPM: 140, daysAgo: 2, place: "Café"),
        ]
        let s = NetworkStanding.standings(from: tests)
        #expect(s.map(\.name) == ["Office", "Home", "Café"])       // unnamed test groups by place
        let home = s.first { $0.name == "Home" }!
        #expect(home.count == 3)
        #expect(home.downloadMbps == 170)                            // median, not dragged down by 5
        #expect(LeaderboardSort.name.sorted(s).map(\.name) == ["Café", "Home", "Office"])
        #expect(LeaderboardSort.latest.sorted(s).first?.name == "Home")
        #expect(LeaderboardSort.upload.sorted(s).first?.name == "Office")
    }

    @Test func scoreScaleBands() {
        #expect(GradeScale.score.grade(85) == .excellent)
        #expect(GradeScale.score.grade(65) == .good)
        #expect(GradeScale.score.grade(39) == .poor)
    }
}
