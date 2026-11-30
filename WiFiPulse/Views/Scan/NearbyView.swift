import Charts
import SwiftUI

/// On-demand scan → "hills" channel map, quietest-channel suggestions and a network list.
struct NearbyView: View {
    @Environment(AppState.self) private var app
    @Environment(\.widthClass) private var widthClass
    @State private var band: Band = .ghz5
    /// Network under the pointer (chart or list) and the one clicked to stay highlighted.
    @State private var hovered: String?
    @State private var pinned: String?

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                switch app.scan {
                case .idle:
                    EmptyStateView(symbol: "dot.radiowaves.left.and.right",
                                   title: "See who's sharing your airwaves",
                                   message: "Scan once to map nearby networks across the channels they use. Scanning only happens when you ask.") {
                        scanButton
                    }
                    .staggeredAppear(0)
                case .scanning:
                    VStack(spacing: 18) {
                        RadarSweep().frame(width: 180, height: 180)
                        Text("Listening for nearby networks…").font(.title3.weight(.medium))
                        Text("This takes a few seconds.").foregroundStyle(.secondary)
                    }
                    .padding(40)
                    .frame(maxWidth: .infinity)
                    .glassSurface(cornerRadius: 22)
                    .transition(.blurReplace)
                case .failed(let message):
                    EmptyStateView(symbol: "exclamationmark.triangle", title: "Scan failed", message: message) { scanButton }
                case .finished(let networks, let date):
                    results(networks, date: date)
                }
            }
            .padding(widthClass == .compact ? 14 : 20)
            .motion(.standard, value: app.scan)
        }
        .pageScroll()
    }

    private var scanButton: some View {
        Button { app.startScan() } label: {
            Label("Scan Now", systemImage: "antenna.radiowaves.left.and.right").frame(minWidth: 120)
        }
        .buttonStyle(.pill(.prominent, size: .large))
    }

    @ViewBuilder
    private func results(_ networks: [ScannedNetwork], date: Date) -> some View {
        let bands = Band.allCases.filter { b in networks.contains { $0.band == b } || app.supportedChannels[b]?.isEmpty == false }
        let onBand = networks.filter { $0.band == band }
        let quiet = ChannelMath.quietestChannels(band: band, networks: networks, supported: app.supportedChannels[band] ?? [])
        let colors = NetworkColors.assign(onBand)
        let focus = hovered ?? pinned

        GlassEffectContainer(spacing: 16) {
            VStack(spacing: 16) {
                GlassCard("Channel map", symbol: "mountain.2", info: .channelMap) {
                    HStack(spacing: 10) {
                        Text("Scanned \(date, format: .dateTime.hour().minute())").font(.caption).foregroundStyle(.secondary)
                        Button { app.startScan() } label: { Label("Rescan", systemImage: "arrow.clockwise") }
                            .buttonStyle(.pill(size: .small))
                    }
                } content: {
                    PillPicker(selection: $band, options: bands.map { b in
                        .init(value: b, title: b.label, badge: "\(networks.filter { $0.band == b }.count)")
                    }, size: .small)

                    if onBand.isEmpty {
                        Text("No networks found on \(band.label).")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, minHeight: 220)
                    } else {
                        ChannelHills(networks: onBand, band: band, quiet: quiet.map(\.channel), colors: colors,
                                     focus: focus, hovered: $hovered, pinned: $pinned)
                            .frame(height: 260)
                            .id(band)
                            .transition(.blurReplace)
                    }
                }
                .staggeredAppear(0)

                let side = widthClass == .wide
                (side ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))) {
                    QuietChannelsCard(band: band, quiet: quiet, current: app.snapshot)
                        .frame(maxWidth: side ? 340 : .infinity)
                    NetworkList(networks: onBand, colors: colors, focus: focus, hovered: $hovered, pinned: $pinned)
                }
                .fixedSize(horizontal: false, vertical: true)
                .staggeredAppear(1)
            }
            .motion(.standard, value: band)
        }
        .onAppear { if let b = app.snapshot?.band { band = b } }
        .onChange(of: band) { hovered = nil; pinned = nil }
    }
}

/// Distinct colours per network on a band, so each hill matches its row in the list.
enum NetworkColors {
    static let palette: [Color] = [
        Color(red: 0.98, green: 0.45, blue: 0.55), Color(red: 0.69, green: 0.48, blue: 0.98),
        Color(red: 0.98, green: 0.69, blue: 0.20), Color(red: 0.35, green: 0.78, blue: 0.36),
        Color(red: 0.95, green: 0.55, blue: 0.85), Color(red: 0.45, green: 0.55, blue: 0.98),
        Color(red: 0.85, green: 0.80, blue: 0.35), Color(red: 0.98, green: 0.60, blue: 0.45),
    ]

    /// Your network is always the app accent; others get palette colours in signal order.
    static func assign(_ networks: [ScannedNetwork]) -> [String: Color] {
        var result: [String: Color] = [:]
        var i = 0
        for n in networks.sorted(by: { $0.rssi > $1.rssi }) {
            if n.isCurrent { result[n.id] = Palette.accent; continue }
            result[n.id] = palette[i % palette.count]
            i += 1
        }
        return result
    }
}

/// Each network is a smooth hill across the channels it occupies; height is loudness.
/// Hover a hill (or a row in the list) to light it up and label it; click a row to keep it lit.
private struct ChannelHills: View {
    let networks: [ScannedNetwork]
    let band: Band
    let quiet: [Int]
    let colors: [String: Color]
    let focus: String?
    @Binding var hovered: String?
    @Binding var pinned: String?

    @State private var grown = false
    @State private var labelWidth: CGFloat = 220
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct HillPoint: Identifiable {
        let id: Int
        let x: Double
        let y: Double
    }

    /// Flat-topped bell: full height across the middle 60 %, cosine shoulders to the edges.
    private static func shape(_ t: Double) -> Double {
        abs(t) >= 1 ? 0 : (abs(t) < 0.6 ? 1 : cos((abs(t) - 0.6) / 0.4 * .pi / 2))
    }

    private func geometry(_ n: ScannedNetwork) -> (center: Double, half: Double, height: Double) {
        (ChannelMath.centerChannel(primary: n.channel, band: band, widthMHz: n.widthMHz),
         ChannelMath.halfSpan(widthMHz: n.widthMHz), Double(max(0, n.rssi + 100)))
    }

    private func points(for n: ScannedNetwork) -> [HillPoint] {
        let g = geometry(n)
        return (0...12).map { i in
            let t = Double(i) / 12 * 2 - 1
            return HillPoint(id: i, x: g.center + t * g.half, y: g.height * Self.shape(t) * (grown ? 1 : 0))
        }
    }

    /// The hill under the pointer: among hills covering `x` that reach above `y`, the lowest one
    /// (the innermost, i.e. what's visually under the cursor).
    private func network(atChannel x: Double, strength y: Double) -> ScannedNetwork? {
        networks
            .map { n -> (ScannedNetwork, Double) in
                let g = geometry(n)
                return (n, g.height * Self.shape((x - g.center) / g.half))
            }
            .filter { $0.1 > 0 && $0.1 >= y }
            .min { $0.1 < $1.1 }?.0
    }

    var body: some View {
        // Draw order: others, then current, then the focused hill on top.
        let sorted = networks.sorted { a, b in
            let ra = a.id == focus ? 2 : (a.isCurrent ? 1 : 0), rb = b.id == focus ? 2 : (b.isCurrent ? 1 : 0)
            return ra < rb
        }
        let labelled = focus ?? networks.first(where: \.isCurrent)?.id

        Chart {
            ForEach(quiet, id: \.self) { ch in
                RectangleMark(xStart: .value("From", Double(ch) - 2), xEnd: .value("To", Double(ch) + 2),
                              yStart: .value("Low", 0), yEnd: .value("High", 80))
                    .foregroundStyle(Palette.excellent.opacity(0.10))
                    .annotation(position: .top, alignment: .center, spacing: 2) {
                        Text("\(ch)").font(.caption2.weight(.bold)).foregroundStyle(Palette.excellent)
                    }
            }

            ForEach(sorted) { n in
                let c = colors[n.id] ?? .secondary
                let isFocus = n.id == focus
                let dimmed = focus != nil && !isFocus
                ForEach(points(for: n)) { p in
                    AreaMark(x: .value("Channel", p.x), y: .value("Strength", p.y),
                             series: .value("Network", n.id), stacking: .unstacked)
                        .foregroundStyle(c.opacity(dimmed ? 0.04 : (isFocus || n.isCurrent ? 0.32 : 0.14)))
                        .interpolationMethod(.catmullRom)
                    LineMark(x: .value("Channel", p.x), y: .value("Strength", p.y), series: .value("Network", n.id))
                        .foregroundStyle(c.opacity(dimmed ? 0.25 : 1))
                        .lineStyle(StrokeStyle(lineWidth: isFocus || n.isCurrent ? 2.5 : 1.4))
                        .interpolationMethod(.catmullRom)
                }
            }
        }
        .chartXScale(domain: ChannelMath.axisRange(for: band))
        .chartYScale(domain: 0...88)
        .chartYAxis {
            AxisMarks(position: .leading, values: [10, 30, 50, 70]) { value in
                AxisGridLine().foregroundStyle(.primary.opacity(0.06))
                AxisValueLabel { if let v = value.as(Int.self) { Text("\(v - 100) dBm") } }
            }
        }
        .chartXAxis {
            AxisMarks(values: axisChannels) { value in
                AxisGridLine().foregroundStyle(.primary.opacity(0.04))
                AxisValueLabel { if let v = value.as(Int.self) { Text("\(v)") } }
            }
        }
        .chartXAxisLabel("Channel", alignment: .center)
        .chartOverlay { proxy in
            GeometryReader { geo in
                Rectangle().fill(.clear).contentShape(Rectangle())
                    .onContinuousHover { phase in
                        guard case .active(let location) = phase, let frame = proxy.plotFrame.map({ geo[$0] }),
                              let x: Double = proxy.value(atX: location.x - frame.minX),
                              let y: Double = proxy.value(atY: location.y - frame.minY) else {
                            hovered = nil
                            return
                        }
                        let id = network(atChannel: x, strength: y)?.id
                        if id != hovered { withAnimation(Motion.quick) { hovered = id } }
                    }
                    .onTapGesture {
                        withAnimation(Motion.quick) { pinned = pinned == hovered ? nil : hovered }
                    }

                // The name tag lives above the chart (not as a chart annotation), so no other
                // network's outline is drawn over it, and it's kept inside the plot's edges.
                if let id = labelled, let n = networks.first(where: { $0.id == id }),
                   let frame = proxy.plotFrame.map({ geo[$0] }) {
                    let g = geometry(n)
                    if let px = proxy.position(forX: g.center), let py = proxy.position(forY: g.height) {
                        let half = labelWidth / 2
                        HillLabel(network: n, color: colors[n.id] ?? .secondary)
                            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { labelWidth = $0 }
                            .position(x: min(max(frame.minX + px, frame.minX + half), frame.maxX - half),
                                      y: max(frame.minY + py - 18, frame.minY + 12))
                            .opacity(grown ? 1 : 0)
                            .allowsHitTesting(false)
                            .id(id)
                            .transition(.opacity.combined(with: .scale(scale: 0.96)))
                    }
                }
            }
        }
        .onAppear {
            withAnimation(reduceMotion ? Motion.reduced : .spring(duration: 0.9, bounce: 0.25)) { grown = true }
        }
        .accessibilityLabel("Channel map with \(networks.count) networks on \(band.label)")
    }

    private var axisChannels: [Int] {
        switch band {
        case .ghz2: Array(1...14)
        case .ghz5: [36, 52, 64, 100, 116, 132, 149, 165]
        case .ghz6: [1, 17, 33, 49, 65, 81, 93]
        }
    }
}

/// Floating name tag on a hill's peak.
private struct HillLabel: View {
    let network: ScannedNetwork
    let color: Color

    var body: some View {
        HStack(spacing: 6) {
            Circle().fill(color).frame(width: 7, height: 7)
            Text((network.isCurrent ? "You · " : "") + network.displayName)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
            Text("Ch \(network.channel) · \(network.widthMHz) MHz · \(network.rssi) dBm")
                .font(.caption2.monospacedDigit())
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background {
            Capsule()
                .fill(Color(nsColor: .windowBackgroundColor).opacity(0.94))
                .overlay(Capsule().fill(color.opacity(0.16)))
                .overlay(Capsule().strokeBorder(color.opacity(0.55), lineWidth: 1))
                .shadow(color: .black.opacity(0.25), radius: 6, y: 2)
        }
        .fixedSize()
    }
}

private struct QuietChannelsCard: View {
    let band: Band
    let quiet: [(channel: Int, score: Double)]
    let current: WiFiSnapshot?

    var body: some View {
        GlassCard("Quietest channels", symbol: "leaf") {
            if let best = quiet.first {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("Channel").foregroundStyle(.secondary)
                        Text("\(best.channel)").font(Typography.bigNumber).foregroundStyle(Palette.excellent)
                    }
                    Text(advice(best.channel))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if quiet.count > 1 {
                        Text("Also quiet: \(quiet.dropFirst().map { "\($0.channel)" }.joined(separator: ", "))")
                            .font(.caption)
                            .foregroundStyle(.tertiary)
                    }
                }
            } else {
                Text("Not enough data for \(band.label).").foregroundStyle(.secondary)
            }
        }
    }

    private func advice(_ best: Int) -> String {
        guard let current, current.band == band, let ch = current.channel else {
            return "If your router uses \(band.label), setting it to this channel would mean fewer neighbours sharing your airtime."
        }
        if ch == best { return "You're already on the quietest channel. Nice." }
        return "Your router is on \(ch). Switching it to \(best) in the router's settings would mean fewer neighbours competing for airtime."
    }
}

private struct NetworkList: View {
    let networks: [ScannedNetwork]
    let colors: [String: Color]
    let focus: String?
    @Binding var hovered: String?
    @Binding var pinned: String?
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        GlassCard("Networks", symbol: "list.bullet", accessory: {
            Text("\(networks.count)").font(.callout.monospacedDigit()).foregroundStyle(.secondary)
        }) {
            VStack(spacing: 2) {
                ForEach(networks.prefix(30)) { n in
                    let color = colors[n.id] ?? .secondary
                    let isFocus = focus == n.id
                    Button {
                        withAnimation(Motion.quick) { pinned = pinned == n.id ? nil : n.id }
                    } label: {
                        HStack(spacing: 10) {
                            Capsule().fill(color).frame(width: 4, height: 18)
                            Image(systemName: "wifi", variableValue: min(max(Double(n.rssi + 90) / 45, 0.05), 1))
                                .foregroundStyle(color)
                                .frame(width: 20)
                            Text(n.displayName)
                                .fontWeight(n.isCurrent || isFocus ? .semibold : .regular)
                                .foregroundStyle(n.ssid == nil ? .secondary : .primary)
                                .lineLimit(1)
                            if n.isCurrent { Tag("YOU", color: Palette.accent) }
                            Spacer()
                            Text(widthClass == .compact ? "Ch \(n.channel)" : "Ch \(n.channel) · \(n.widthMHz) MHz")
                                .foregroundStyle(.secondary)
                            Text("\(n.rssi) dBm")
                                .frame(width: 64, alignment: .trailing)
                                .foregroundStyle(Grading.rssi(n.rssi).color)
                        }
                        .font(.callout.monospacedDigit())
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(color.opacity(isFocus ? 0.16 : 0), in: .rect(cornerRadius: 8))
                        .contentShape(.rect(cornerRadius: 8))
                    }
                    .buttonStyle(.plain)
                    .onHover { inside in
                        withAnimation(Motion.quick) { hovered = inside ? n.id : (hovered == n.id ? nil : hovered) }
                    }
                    .help(pinned == n.id ? "Click to stop highlighting" : "Click to keep this network highlighted on the map")
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(pinned == n.id ? [.isSelected] : [])
                }
                if networks.count > 30 {
                    Text("and \(networks.count - 30) more").font(.caption).foregroundStyle(.tertiary)
                }
            }
        }
    }
}

/// Radar shown while a scan runs: range rings and crosshairs, a sweep with a fading comet tail
/// behind a bright leading edge, and soft sonar pulses from the centre. Drawn in one `Canvas` per
/// frame and only on screen during a scan (allowed by the energy budget). Reduce Motion shows a
/// still radar with a gently pulsing icon instead.
private struct RadarSweep: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let period = 2.6          // seconds per revolution
    private static let tail = 100.0          // degrees of fading trail
    private static let pulsePeriod = 2.6

    var body: some View {
        ZStack {
            if reduceMotion {
                Canvas { ctx, size in Self.drawStatic(ctx, size) }
                Image(systemName: "antenna.radiowaves.left.and.right")
                    .font(.system(size: 30, weight: .semibold))
                    .foregroundStyle(Palette.accent)
                    .symbolEffect(.pulse)
            } else {
                TimelineView(.animation) { timeline in
                    let t = timeline.date.timeIntervalSinceReferenceDate
                    Canvas { ctx, size in
                        Self.drawStatic(ctx, size)
                        Self.drawPulses(ctx, size, t: t)
                        Self.drawSweep(ctx, size, t: t)
                        Self.drawCenter(ctx, size)
                    }
                }
            }
        }
        .accessibilityElement()
        .accessibilityLabel("Scanning for nearby networks")
    }

    private static func geometry(_ size: CGSize) -> (center: CGPoint, radius: CGFloat) {
        (CGPoint(x: size.width / 2, y: size.height / 2), min(size.width, size.height) / 2 - 2)
    }

    /// Disc, rings, crosshairs and rim ticks.
    private static func drawStatic(_ ctx: GraphicsContext, _ size: CGSize) {
        let (c, r) = geometry(size)
        let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        ctx.fill(disc, with: .radialGradient(Gradient(colors: [Palette.accent.opacity(0.14), Palette.accent.opacity(0.03)]),
                                             center: c, startRadius: 0, endRadius: r))
        for (i, f) in [0.25, 0.5, 0.75, 1.0].enumerated() {
            let rr = r * f
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                       with: .color(Palette.accent.opacity(i == 3 ? 0.35 : 0.14)), lineWidth: i == 3 ? 1.2 : 0.8)
        }
        var cross = Path()
        cross.move(to: CGPoint(x: c.x - r, y: c.y)); cross.addLine(to: CGPoint(x: c.x + r, y: c.y))
        cross.move(to: CGPoint(x: c.x, y: c.y - r)); cross.addLine(to: CGPoint(x: c.x, y: c.y + r))
        ctx.stroke(cross, with: .color(Palette.accent.opacity(0.1)), lineWidth: 0.8)
        for k in 0..<36 {
            let a = Double(k) * 10 * .pi / 180
            let inner = r - (k.isMultiple(of: 3) ? 7 : 4)
            var tick = Path()
            tick.move(to: CGPoint(x: c.x + cos(a) * inner, y: c.y + sin(a) * inner))
            tick.addLine(to: CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r))
            ctx.stroke(tick, with: .color(Palette.accent.opacity(k.isMultiple(of: 3) ? 0.4 : 0.2)), lineWidth: 1)
        }
    }

    /// Two staggered rings expanding and fading from the centre.
    private static func drawPulses(_ ctx: GraphicsContext, _ size: CGSize, t: Double) {
        let (c, r) = geometry(size)
        for k in 0..<2 {
            let p = ((t / pulsePeriod) + Double(k) * 0.5).truncatingRemainder(dividingBy: 1)
            let eased = 1 - pow(1 - p, 2)
            let rr = r * eased
            ctx.stroke(Path(ellipseIn: CGRect(x: c.x - rr, y: c.y - rr, width: rr * 2, height: rr * 2)),
                       with: .color(Palette.accent.opacity(0.4 * (1 - p))), lineWidth: 1.5)
        }
    }

    /// Conic "comet": transparent everywhere except the trail just behind the leading edge.
    private static func drawSweep(_ ctx: GraphicsContext, _ size: CGSize, t: Double) {
        let (c, r) = geometry(size)
        let lead = (t / period).truncatingRemainder(dividingBy: 1) * 360 - 90   // start at 12 o'clock
        let tailStart = 1 - tail / 360
        // Conic locations run clockwise from `lead`: the trail occupies the end of the range.
        let gradient = Gradient(stops: [
            .init(color: Palette.accent.opacity(0), location: 0),
            .init(color: Palette.accent.opacity(0), location: tailStart),
            .init(color: Palette.accent.opacity(0.14), location: tailStart + 0.4 * (1 - tailStart)),
            .init(color: Palette.accent.opacity(0.42), location: tailStart + 0.85 * (1 - tailStart)),
            .init(color: Palette.accent.opacity(0.7), location: 0.997),
            .init(color: Palette.accent.opacity(0), location: 1),
        ])
        let disc = Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2))
        ctx.fill(disc, with: .conicGradient(gradient, center: c, angle: .degrees(lead)))

        // Leading edge with a soft glow.
        let a = lead * .pi / 180
        var edge = Path()
        edge.move(to: c)
        edge.addLine(to: CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r))
        var glow = ctx
        glow.addFilter(.blur(radius: 4))
        glow.stroke(edge, with: .color(Palette.accent.opacity(0.8)), lineWidth: 4)
        ctx.stroke(edge, with: .linearGradient(Gradient(colors: [Palette.accent.opacity(0.4), .white.opacity(0.95)]),
                                               startPoint: c, endPoint: CGPoint(x: c.x + cos(a) * r, y: c.y + sin(a) * r)),
                   style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
    }

    private static func drawCenter(_ ctx: GraphicsContext, _ size: CGSize) {
        let (c, _) = geometry(size)
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 12, y: c.y - 12, width: 24, height: 24)),
                 with: .radialGradient(Gradient(colors: [Palette.accent.opacity(0.6), Palette.accent.opacity(0)]),
                                       center: c, startRadius: 0, endRadius: 12))
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - 4, y: c.y - 4, width: 8, height: 8)), with: .color(.white))
    }
}
