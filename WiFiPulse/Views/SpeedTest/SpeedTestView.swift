import SwiftUI

/// On-demand speed test using Apple's `networkQuality`. The dial shows *live* throughput from our
/// own byte counters while the test runs, then the measured result lands with a small spring.
struct SpeedTestView: View {
    @Environment(AppState.self) private var app
    @Environment(\.contentWidth) private var contentWidth
    @AppStorage(SettingsKey.speedUnit) private var unit: SpeedUnit = .megabits

    var body: some View {
        ScrollView {
            VStack(spacing: 18) {
                GlassEffectContainer(spacing: 18) {
                    VStack(spacing: 22) {
                        let dial = min(330, max(240, contentWidth - 120))
                        SpeedDial(app: app, unit: unit)
                            .frame(width: dial, height: dial)

                        controls
                    }
                    .padding(.vertical, 28)
                    .frame(maxWidth: .infinity)
                    .glassSurface(cornerRadius: 22)
                    .staggeredAppear(0)
                }

                if !app.speedTest.isRunning, let latest = app.savedTests.tests.first {
                    LatestResult(test: latest, unit: unit)
                        .id(latest.id)
                        .transition(.scale(scale: 0.96).combined(with: .opacity))
                }

                if case .failed(let message) = app.speedTest {
                    EmptyStateView(symbol: "exclamationmark.triangle", title: "The test didn't finish", message: message)
                        .transition(.blurReplace)
                }

                LeaderboardSection(store: app.savedTests, unit: unit)
                    .staggeredAppear(2)

                Text("Uses Apple's built-in networkQuality tool")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 520)
            }
            .padding(20)
            .motion(.standard, value: app.speedTest)
        }
        .pageScroll()
    }

    @ViewBuilder private var controls: some View {
        if app.speedTest.isRunning {
            Button(role: .cancel) { app.cancelSpeedTest() } label: {
                Label("Stop", systemImage: "stop.fill").frame(minWidth: 120)
            }
            .buttonStyle(.pill(size: .large))
        } else {
            Button { app.startSpeedTest() } label: {
                Label(app.savedTests.tests.isEmpty ? "Start Test" : "Test Again", systemImage: "play.fill")
                    .frame(minWidth: 140)
            }
            .buttonStyle(.pill(.prominent, size: .large))
            .disabled(app.status != .connected)
            .keyboardShortcut(.defaultAction)
        }
    }
}

/// Log-scaled dial (0 → 1 Gbps) with a pulse ring while measuring.
private struct SpeedDial: View {
    let app: AppState
    let unit: SpeedUnit

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private enum Phase { case idle, connecting, download, upload, done }

    private var phase: Phase {
        switch app.speedTest {
        case .running:
            guard let s = app.latestThroughput else { return .connecting }
            let peak = max(s.downBytesPerSecond, s.upBytesPerSecond)
            if peak < 250_000 { return .connecting }          // < 2 Mbps: still handshaking
            return s.upBytesPerSecond > s.downBytesPerSecond ? .upload : .download
        case .finished: return .done
        default: return .idle
        }
    }

    /// Bytes/s shown on the dial right now.
    private var displayed: Double {
        switch app.speedTest {
        case .running:
            guard let s = app.latestThroughput else { return 0 }
            return phase == .upload ? s.upBytesPerSecond : s.downBytesPerSecond
        case .finished(let r): return r.downloadBitsPerSecond / 8
        default: return 0
        }
    }

    private static func fraction(bytesPerSecond: Double) -> Double {
        let mbps = bytesPerSecond * 8 / 1_000_000
        return min(log10(1 + mbps) / log10(1 + 1000), 1)
    }

    var body: some View {
        let color = phase == .upload ? Palette.upload : Palette.download
        let gradient = Gradient(colors: [color.opacity(0.55), color])
        let f = SpeedFormatter.format(bytesPerSecond: displayed, unit: unit)

        ZStack {
            if app.speedTest.isRunning && !reduceMotion {
                Circle()
                    .stroke(color.opacity(0.35), lineWidth: 2)
                    .phaseAnimator([false, true]) { view, expanded in
                        view.scaleEffect(expanded ? 1.06 : 0.9).opacity(expanded ? 0 : 0.9)
                    } animation: { expanded in
                        expanded ? .easeOut(duration: 1.4) : .linear(duration: 0.01)
                    }
                    .transition(.opacity)
            }

            RingGauge(fraction: Self.fraction(bytesPerSecond: displayed), lineWidth: 18, gradient: gradient, tickCount: 35) {
                VStack(spacing: 4) {
                    Text(phaseTitle)
                        .eyebrow()
                        .contentTransition(.opacity)
                    Text(phase == .idle || phase == .connecting ? "—" : f.text)
                        .font(.system(size: 64, weight: .semibold, design: .rounded))
                        .numeric(f.value)
                        .foregroundStyle(phase == .idle ? AnyShapeStyle(.tertiary) : AnyShapeStyle(.primary))
                    Text(f.unit)
                        .font(.title3.weight(.medium))
                        .foregroundStyle(.secondary)
                    if case .running(let started) = app.speedTest {
                        TimelineView(.periodic(from: started, by: 1)) { context in
                            Text("\(Int(context.date.timeIntervalSince(started))) s")
                                .font(.callout.monospacedDigit())
                                .foregroundStyle(.tertiary)
                        }
                    }
                }
            }
        }
        .motion(.quick, value: phase == .upload)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(phaseTitle)
        .accessibilityValue(phase == .idle ? "" : "\(f.text) \(f.unit)")
    }

    private var phaseTitle: String {
        switch phase {
        case .idle: "Ready"
        case .connecting: "Connecting…"
        case .download: "Measuring download"
        case .upload: "Measuring upload"
        case .done: "Download"
        }
    }
}

// MARK: - Result tiles

/// The latest result as an even row of tiles: every tile the same width, each graded.
private struct LatestResult: View {
    let test: SavedSpeedTest
    let unit: SpeedUnit
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let columns = switch widthClass {
        case .wide: 6
        case .regular: 3
        case .compact: 2
        }
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Text("Latest result").eyebrow()
                Text("· \(test.displayPlace) · \(test.date.formatted(date: .abbreviated, time: .shortened))")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: columns), spacing: 12) {
                ForEach(Array(tiles.enumerated()), id: \.offset) { index, tile in
                    ResultTile(tile: tile).staggeredAppear(index)
                }
            }
        }
    }

    private var tiles: [ResultTile.Model] {
        let d = SpeedFormatter.format(bitsPerSecond: test.downloadMbps * 1_000_000, unit: unit)
        let u = SpeedFormatter.format(bitsPerSecond: test.uploadMbps * 1_000_000, unit: unit)
        let worstRPM = [test.downloadRPM, test.uploadRPM].compactMap { $0 }.min()
        return [
            .init(title: "Download", symbol: "arrow.down", color: Palette.download, term: .downloadSpeed,
                  value: d.text, unit: d.unit, graded: test.downloadMbps),
            .init(title: "Upload", symbol: "arrow.up", color: Palette.upload, term: .uploadSpeed,
                  value: u.text, unit: u.unit, graded: test.uploadMbps),
            .init(title: "Idle latency", symbol: "moon.zzz", color: Palette.accent, term: .idleLatency,
                  value: Self.ms(test.idleLatencyMs), unit: "ms", graded: test.idleLatencyMs),
            .init(title: "Loaded latency", symbol: "flame", color: Palette.fair, term: .loadedLatency,
                  value: Self.ms(test.loadedLatencyMs), unit: "ms", graded: test.loadedLatencyMs),
            .init(title: "Responsiveness", symbol: "bolt.horizontal", color: Palette.excellent, term: .rpm,
                  value: worstRPM.map { "\(Int($0.rounded()))" } ?? "—", unit: "RPM", graded: worstRPM,
                  detail: rpmDetail),
            .init(title: "Bufferbloat", symbol: "tray.full", color: Palette.grade(test.bufferbloatMs.map(Grading.bufferbloat)),
                  term: .bufferbloat, value: test.bufferbloatMs.map { "+\(Int($0.rounded()))" } ?? "—", unit: "ms",
                  graded: test.bufferbloatMs),
        ]
    }

    private var rpmDetail: String? {
        guard let d = test.downloadRPM, let u = test.uploadRPM else { return nil }
        return "↓ \(Int(d.rounded()))  ·  ↑ \(Int(u.rounded()))"
    }

    static func ms(_ v: Double?) -> String { v.map { "\(Int($0.rounded()))" } ?? "—" }
}

private struct ResultTile: View {
    struct Model {
        let title: String
        let symbol: String
        let color: Color
        let term: GlossaryTerm
        let value: String
        let unit: String
        /// The number the grade scale is applied to (in the scale's own unit).
        let graded: Double?
        var detail: String? = nil
    }

    let tile: Model

    var body: some View {
        let grade = tile.graded.flatMap { v in tile.term.scale.map { $0.grade(v) } }
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 5) {
                Image(systemName: tile.symbol)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(tile.color)
                Text(tile.title)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .minimumScaleFactor(0.75)
                InfoTip(term: tile.term, value: tile.graded)
                Spacer(minLength: 0)
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(tile.value)
                    .font(Typography.bigNumber)
                    .monospacedDigit()
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(tile.unit)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
            HStack(spacing: 6) {
                if let grade { GradePill(grade: grade, compact: true) }
                if let detail = tile.detail {
                    Text(detail)
                        .font(.caption2.monospacedDigit())
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, minHeight: 128, alignment: .topLeading)
        .glassSurface()
        .accessibilityElement(children: .combine)
    }
}
