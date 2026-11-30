import Charts
import SwiftUI

/// Last 60 s of download/upload as smooth gradient areas. New points slide in from the right.
struct SpeedChartCard: View {
    @Environment(AppState.self) private var app
    @AppStorage(SettingsKey.speedUnit) private var unit: SpeedUnit = .megabits

    var body: some View {
        let samples = app.throughput
        let peakDown = samples.map(\.downBytesPerSecond).max() ?? 0
        let peakUp = samples.map(\.upBytesPerSecond).max() ?? 0

        GlassCard("Live speed", symbol: "waveform.path.ecg", info: .throughput) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 14) {
                    legend("Download", Palette.download, peak: peakDown, showPeak: true)
                    legend("Upload", Palette.upload, peak: peakUp, showPeak: true)
                }
                HStack(spacing: 10) {
                    legend("Down", Palette.download, peak: peakDown, showPeak: false)
                    legend("Up", Palette.upload, peak: peakUp, showPeak: false)
                }
            }
        } content: {
            LiveSpeedChart(samples: samples, unit: unit)
                .frame(height: 200)
        }
    }

    private func legend(_ title: String, _ color: Color, peak: Double, showPeak: Bool) -> some View {
        let f = SpeedFormatter.format(bytesPerSecond: peak, unit: unit)
        return HStack(spacing: 6) {
            Circle().fill(color).frame(width: 8, height: 8)
            Text(title).foregroundStyle(.secondary)
            if showPeak { Text("peak \(f.text) \(f.unit)").monospacedDigit().foregroundStyle(.tertiary) }
        }
        .font(.caption)
    }
}

struct LiveSpeedChart: View {
    let samples: [ThroughputSample]
    let unit: SpeedUnit

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hoverDate: Date?
    /// Horizontal nudge of the marks layer. The chart is two layers: a static one with axes,
    /// grid and hover, and a marks-only chart sitting in its plot frame. Each second the marks
    /// redraw once with no Charts animation, then only this offset glides back to 0, a pure
    /// transform, so the line slides in from the right without re-laying-out the chart per frame.
    /// In units of one sample step (1 = one second of chart width).
    @State private var slide: CGFloat = 0

    /// Charts use one fixed unit (no auto K/G scaling) so the axis stays stable.
    private func value(_ bytes: Double) -> Double {
        unit == .megabits ? bytes * 8 / 1_000_000 : bytes / 1_000_000
    }

    private var yMax: Double {
        let peak = samples.map { max(value($0.downBytesPerSecond), value($0.upBytesPerSecond)) }.max() ?? 0
        let floor = unit == .megabits ? 1.0 : 0.125
        return Self.niceCeiling(max(peak * 1.2, floor))
    }

    static func niceCeiling(_ v: Double) -> Double {
        let magnitude = pow(10, floor(log10(v)))
        for step in [1.0, 2.0, 2.5, 5.0, 10.0] where step * magnitude >= v { return step * magnitude }
        return 10 * magnitude
    }

    var body: some View {
        let end = samples.last?.date ?? .now
        let start = end.addingTimeInterval(-AppState.chartWindow)
        let yMax = yMax
        let hovered = hoverDate.flatMap { date in samples.min { abs($0.date.timeIntervalSince(date)) < abs($1.date.timeIntervalSince(date)) } }

        // Layer 1: axes, grid and hover. Redraws once a second, never animates.
        Chart {
            if let hovered {
                RuleMark(x: .value("Time", hovered.date))
                    .foregroundStyle(.secondary.opacity(0.5))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 3]))
                    .annotation(position: .top, spacing: 4, overflowResolution: .init(x: .fit(to: .chart), y: .disabled)) {
                        HoverCallout(sample: hovered, unit: unit)
                    }
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...yMax)
        .chartXAxis {
            AxisMarks(values: .stride(by: .second, count: 15)) { value in
                AxisGridLine().foregroundStyle(.primary.opacity(0.06))
                AxisValueLabel {
                    if let date = value.as(Date.self) {
                        let ago = Int(end.timeIntervalSince(date).rounded())
                        Text(ago == 0 ? "now" : "−\(ago)s")
                    }
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine().foregroundStyle(.primary.opacity(0.06))
                AxisValueLabel {
                    if let v = value.as(Double.self) { Text("\(v.formatted(.number.precision(.significantDigits(1...3)))) \(unit.rawValue)") }
                }
            }
        }
        .chartXSelection(value: $hoverDate)
        // Layer 2: the marks, placed exactly over the plot area and clipped to it.
        .chartBackground { proxy in
            GeometryReader { geo in
                if let anchor = proxy.plotFrame {
                    let frame = geo[anchor]
                    SpeedMarks(samples: samples, start: start, end: end, yMax: yMax, value: value)
                        .equatable()
                        .offset(x: slide * frame.width / AppState.chartWindow)
                        .frame(width: frame.width, height: frame.height)
                        .clipped()
                        .offset(x: frame.minX, y: frame.minY)
                }
            }
        }
        .onChange(of: samples.last?.id) {
            guard !reduceMotion, samples.count > 2 else { return }
            var t = Transaction(animation: nil)
            t.disablesAnimations = true
            withTransaction(t) { slide = 1 }
            withAnimation(.smooth(duration: 0.4)) { slide = 0 }
        }
        .overlay {
            if samples.count < 2 {
                Label("Collecting the first seconds…", systemImage: "hourglass")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityLabel("Live speed chart, last 60 seconds")
    }
}

/// Marks-only chart. `Equatable` on the last sample id: SwiftUI skips its body entirely while the
/// parent animates the offset.
private struct SpeedMarks: View, Equatable {
    let samples: [ThroughputSample]
    let start: Date
    let end: Date
    let yMax: Double
    let value: (Double) -> Double

    nonisolated static func == (a: SpeedMarks, b: SpeedMarks) -> Bool {
        MainActor.assumeIsolated {
            a.samples.last?.id == b.samples.last?.id && a.samples.count == b.samples.count && a.yMax == b.yMax
                && a.value(1_000_000) == b.value(1_000_000)
        }
    }

    var body: some View {
        Chart {
            ForEach(samples) { s in
                AreaMark(x: .value("Time", s.date), y: .value("Download", value(s.downBytesPerSecond)),
                         series: .value("Direction", "Download"), stacking: .unstacked)
                    .foregroundStyle(LinearGradient(colors: [Palette.download.opacity(0.45), Palette.download.opacity(0.02)],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.catmullRom)
                LineMark(x: .value("Time", s.date), y: .value("Download", value(s.downBytesPerSecond)),
                         series: .value("Direction", "Download"))
                    .foregroundStyle(Palette.download)
                    .lineStyle(StrokeStyle(lineWidth: 2.2, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.catmullRom)

                AreaMark(x: .value("Time", s.date), y: .value("Upload", value(s.upBytesPerSecond)),
                         series: .value("Direction", "Upload"), stacking: .unstacked)
                    .foregroundStyle(LinearGradient(colors: [Palette.upload.opacity(0.35), Palette.upload.opacity(0.02)],
                                                    startPoint: .top, endPoint: .bottom))
                    .interpolationMethod(.catmullRom)
                LineMark(x: .value("Time", s.date), y: .value("Upload", value(s.upBytesPerSecond)),
                         series: .value("Direction", "Upload"))
                    .foregroundStyle(Palette.upload)
                    .lineStyle(StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
                    .interpolationMethod(.catmullRom)
            }
        }
        .chartXScale(domain: start...end)
        .chartYScale(domain: 0...yMax)
        .chartXAxis(.hidden)
        .chartYAxis(.hidden)
        .chartLegend(.hidden)
    }
}

private struct HoverCallout: View {
    let sample: ThroughputSample
    let unit: SpeedUnit

    var body: some View {
        let d = SpeedFormatter.format(bytesPerSecond: sample.downBytesPerSecond, unit: unit)
        let u = SpeedFormatter.format(bytesPerSecond: sample.upBytesPerSecond, unit: unit)
        VStack(alignment: .leading, spacing: 2) {
            Label("\(d.text) \(d.unit)", systemImage: "arrow.down").foregroundStyle(Palette.download)
            Label("\(u.text) \(u.unit)", systemImage: "arrow.up").foregroundStyle(Palette.upload)
        }
        .font(.caption.weight(.semibold).monospacedDigit())
        .padding(8)
        .glassEffect(.regular, in: .rect(cornerRadius: 10))
    }
}
