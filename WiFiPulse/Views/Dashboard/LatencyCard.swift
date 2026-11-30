import Charts
import SwiftUI

/// Router vs internet ping, jitter, and a bar showing where the delay comes from.
struct LatencyCard: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let l = app.latency
        GlassCard("Latency", symbol: "timer", info: .routerPing) {
            VStack(spacing: 14) {
                LatencyRow(title: "Your router", subtitle: app.routerAddress ?? "finding router…",
                           info: .routerPing, scale: .routerPing, ms: l.routerMs, jitter: l.routerJitterMs, loss: l.routerLoss,
                           series: app.latencySamples.map(\.routerMs))
                Divider()
                LatencyRow(title: "The internet", subtitle: AppState.pingTarget,
                           info: .internetPing, scale: .internetPing, ms: l.internetMs, jitter: l.internetJitterMs, loss: l.internetLoss,
                           series: app.latencySamples.map(\.internetMs))
                DelaySplit(router: l.routerMs, internet: l.internetMs)
                    .padding(.top, 2)
                PingChart(samples: app.latencySamples)
                    .frame(minHeight: 70, maxHeight: .infinity)
            }
            .frame(maxHeight: .infinity, alignment: .top)
        }
    }
}

private struct LatencyRow: View {
    let title: String
    let subtitle: String
    let info: GlossaryTerm
    /// Router and internet hops have different "good" ranges.
    let scale: GradeScale
    let ms: Double?
    let jitter: Double?
    let loss: Double
    let series: [Double?]

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text(title).font(.callout.weight(.medium))
                        .help(ms == nil && loss >= 1 ? "Some routers are set to ignore pings. That's harmless; WiFi Pulse just can't measure this hop, so it's left out of the grade." : "")
                    InfoTip(term: info, value: ms)
                }
                Text(subtitle).font(.caption.monospaced()).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 4)
            ViewThatFits(in: .horizontal) {
                PingSparkline(values: series, scale: scale).frame(width: 76, height: 26)
                Color.clear.frame(width: 0, height: 26)
            }
            VStack(alignment: .trailing, spacing: 1) {
                if let ms {
                    Text(ms.msText)
                        .font(.title3.weight(.semibold))
                        .numeric(ms)
                        .foregroundStyle(scale.grade(ms).color)
                } else {
                    Text("—").font(.title3.weight(.semibold)).foregroundStyle(.tertiary)
                }
                Group {
                    if ms == nil && loss >= 1 && series.count >= 3 {
                        Text("doesn't answer pings")
                    } else if loss > 0.05 {
                        Text("\(Int((loss * 100).rounded()))% lost").foregroundStyle(Palette.poor)
                    } else if let jitter {
                        Text("±\(jitter.msText) jitter")
                    } else {
                        Text("measuring")
                    }
                }
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
                .help(GlossaryTerm.jitter.plain)
            }
            .frame(minWidth: 84, alignment: .trailing)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(ms.map { "\($0.msText), jitter \(jitter?.msText ?? "unknown")" } ?? "measuring")
    }
}

/// One bar per ping (newest right). Timeouts show as a small red stub, so loss is visible without colour alone.
private struct PingSparkline: View {
    let values: [Double?]
    let scale: GradeScale

    var body: some View {
        let slots = AppState.latencyWindow
        let padded = Array(repeating: Double?.none, count: max(0, slots - values.count)).map { _ in PingSlot.empty }
            + values.map { $0.map(PingSlot.value) ?? .lost }
        let peak = max(values.compactMap { $0 }.max() ?? 1, 10)
        let neverAnswers = values.count >= 3 && values.allSatisfy { $0 == nil }

        HStack(alignment: .bottom, spacing: 2) {
            ForEach(Array(padded.enumerated()), id: \.offset) { _, slot in
                switch slot {
                case .empty:
                    Capsule().fill(.primary.opacity(0.06)).frame(height: 3)
                case .lost:
                    Capsule().fill(neverAnswers ? AnyShapeStyle(.quaternary) : AnyShapeStyle(Palette.poor)).frame(height: neverAnswers ? 3 : 5)
                case .value(let v):
                    Capsule()
                        .fill(scale.grade(v).color.opacity(0.85))
                        .frame(height: max(3, 26 * min(v / peak, 1)))
                }
            }
        }
        .accessibilityHidden(true)
    }

    private enum PingSlot { case empty, lost, value(Double) }
}

/// "Where does the delay come from?" Wi-Fi + router vs everything beyond it.
private struct DelaySplit: View {
    let router: Double?
    let internet: Double?

    var body: some View {
        if let router, let internet, internet > 0 {
            let local = min(router, internet)
            let beyond = max(internet - router, 0)
            let total = max(local + beyond, 0.001)
            VStack(alignment: .leading, spacing: 6) {
                Text("Where the delay comes from").eyebrow()
                GeometryReader { geo in
                    HStack(spacing: 3) {
                        Capsule().fill(Palette.accent.gradient)
                            .frame(width: max(6, (geo.size.width - 3) * local / total))
                        Capsule().fill(Palette.upload.gradient)
                    }
                }
                .frame(height: 8)
                .motion(.gentle, value: local / total)
                HStack {
                    Label("Wi-Fi & router \(local.msText)", systemImage: "wifi.router")
                        .foregroundStyle(Palette.accent)
                    Spacer()
                    Label("Beyond \(beyond.msText)", systemImage: "globe")
                        .foregroundStyle(Palette.upload)
                }
                .font(.caption.weight(.medium).monospacedDigit())
                .labelStyle(.titleAndIcon)
            }
            .accessibilityElement(children: .combine)
            .transition(.opacity)
        }
    }
}

/// Last 30 s of pings: fills whatever height the card has (it pairs with the taller Signal card).
private struct PingChart: View {
    let samples: [LatencySample]

    var body: some View {
        let router = samples.compactMap { s in s.routerMs.map { (s.date, $0) } }
        let internet = samples.compactMap { s in s.internetMs.map { (s.date, $0) } }
        VStack(alignment: .leading, spacing: 6) {
            Text("Last 30 seconds").eyebrow()
            Chart {
                ForEach(internet, id: \.0) { date, ms in
                    AreaMark(x: .value("Time", date), y: .value("Internet", ms), series: .value("Hop", "Internet"))
                        .foregroundStyle(LinearGradient(colors: [Palette.upload.opacity(0.3), Palette.upload.opacity(0)],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", date), y: .value("Internet", ms), series: .value("Hop", "Internet"))
                        .foregroundStyle(Palette.upload)
                        .interpolationMethod(.monotone)
                }
                ForEach(router, id: \.0) { date, ms in
                    LineMark(x: .value("Time", date), y: .value("Router", ms), series: .value("Hop", "Router"))
                        .foregroundStyle(Palette.accent)
                        .interpolationMethod(.monotone)
                }
            }
            .chartXAxis(.hidden)
            .chartYAxis {
                AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { value in
                    AxisGridLine().foregroundStyle(.primary.opacity(0.06))
                    AxisValueLabel { if let v = value.as(Double.self) { Text("\(Int(v)) ms") } }
                }
            }
            .overlay {
                if internet.count < 2 && router.count < 2 {
                    Text("Collecting pings…").font(.caption).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityLabel("Ping history, last 30 seconds")
    }
}
