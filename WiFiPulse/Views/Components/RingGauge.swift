import AppKit
import QuartzCore
import SwiftUI

/// A 270° gauge with a health-gradient arc, a bright cap and tick marks.
///
/// Built from trimmed shapes (GPU-stroked) rather than `Canvas`, so an animated change costs
/// almost nothing on the CPU. Ticks are static and drawn once.
struct RingGauge<Center: View>: View {
    var fraction: Double
    var lineWidth: CGFloat = 14
    var gradient: Gradient = Palette.healthGradient
    var tickCount = 28
    @ViewBuilder var center: Center

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static var sweep: Double { 0.75 }               // 270° of the circle
    private static var startRotation: Angle { .degrees(135) } // opening at the bottom

    var body: some View {
        let f = min(max(fraction, 0), 1)
        // The angular gradient spans 360°; squeeze its stops into our 270° so full = last colour.
        // The round start cap sits just *before* 0°, i.e. at the wrap-around end of the gradient,
        // so blend back to the first colour in the unused 90° (keeps the end cap's colour intact).
        let stops = gradient.stops
        let squeezed = Gradient(stops: stops.map { .init(color: $0.color, location: $0.location * Self.sweep) } + [
            .init(color: stops.last?.color ?? .clear, location: Self.sweep + 0.04),
            .init(color: stops.first?.color ?? .clear, location: 0.96),
        ])
        let arcGradient = AngularGradient(gradient: squeezed, center: .center, startAngle: .zero, endAngle: .degrees(360))

        ZStack {
            Ticks(count: tickCount, lineWidth: lineWidth)

            Group {
                Circle()
                    .trim(from: 0, to: Self.sweep)
                    .stroke(.primary.opacity(0.08), style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

                // Soft glow under the arc.
                Circle()
                    .trim(from: 0, to: Self.sweep * f)
                    .stroke(arcGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))
                    .blur(radius: lineWidth * 0.6)
                    .opacity(0.45)

                Circle()
                    .trim(from: 0, to: Self.sweep * f)
                    .stroke(arcGradient, style: StrokeStyle(lineWidth: lineWidth, lineCap: .round))

                // Cap: a bright dot riding the tip of the arc.
                Color.clear
                    .modifier(RingCap(angle: .degrees(360 * Self.sweep * f), diameter: lineWidth * 0.62))
                    .opacity(f > 0.005 ? 1 : 0)
            }
            .rotationEffect(Self.startRotation)
            .padding(lineWidth / 2 + 10)
            .animation(Motion.animation(.gentle, reduceMotion: reduceMotion), value: f)

            center
        }
        .aspectRatio(1, contentMode: .fit)
    }
}

/// Positions the cap on the circle's edge at `angle`; animatable so it follows the arc.
private struct RingCap: ViewModifier, Animatable {
    var angle: Angle
    let diameter: CGFloat

    nonisolated var animatableData: Double {
        get { angle.radians }
        set { angle = .radians(newValue) }
    }

    func body(content: Content) -> some View {
        GeometryReader { geo in
            let r = min(geo.size.width, geo.size.height) / 2
            Circle()
                .fill(.white.opacity(0.95))
                .frame(width: diameter, height: diameter)
                .position(x: geo.size.width / 2 + cos(angle.radians) * r,
                          y: geo.size.height / 2 + sin(angle.radians) * r)
        }
    }
}

/// Static tick marks outside the track (drawn once; never animated).
private struct Ticks: View {
    let count: Int
    let lineWidth: CGFloat

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            let center = CGPoint(x: size.width / 2, y: size.height / 2)
            let radius = side / 2 - 10 - lineWidth / 2
            for i in 0...count {
                let t = Double(i) / Double(count)
                let angle = (135 + 270 * t) * .pi / 180
                let r1 = radius + lineWidth / 2 + 4
                let r2 = r1 + (i % 7 == 0 ? 6 : 3)
                var tick = Path()
                tick.move(to: CGPoint(x: center.x + cos(angle) * r1, y: center.y + sin(angle) * r1))
                tick.addLine(to: CGPoint(x: center.x + cos(angle) * r2, y: center.y + sin(angle) * r2))
                context.stroke(tick, with: .color(.primary.opacity(i % 7 == 0 ? 0.3 : 0.14)), lineWidth: 1)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A heartbeat ripple: one expanding ring per measurement.
///
/// Implemented with Core Animation so the animation runs in the render server: the app does no
/// per-frame work at all, which matters because it fires every couple of seconds.
struct PulseRipple: View {
    var trigger: Int
    var color: Color

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            Circle()
                .fill(RadialGradient(colors: [color.opacity(0.35), color.opacity(0)], center: .center,
                                     startRadius: 0, endRadius: 60))
                .scaleEffect(0.9)
            if !reduceMotion {
                RippleLayer(trigger: trigger, color: NSColor(color))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct RippleLayer: NSViewRepresentable {
    let trigger: Int
    let color: NSColor

    func makeNSView(context: Context) -> RippleView { RippleView() }

    func updateNSView(_ view: RippleView, context: Context) {
        view.ringColor = color
        if view.lastTrigger != trigger {
            if view.lastTrigger != nil { view.fire() }
            view.lastTrigger = trigger
        }
    }

    final class RippleView: NSView {
        var lastTrigger: Int?
        var ringColor: NSColor = .systemTeal {
            didSet { ring.strokeColor = ringColor.withAlphaComponent(0.6).cgColor }
        }
        private let ring = CAShapeLayer()

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            ring.fillColor = nil
            ring.lineWidth = 1.5
            ring.opacity = 0
            layer?.addSublayer(ring)
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func layout() {
            super.layout()
            ring.frame = bounds
            ring.path = CGPath(ellipseIn: bounds.insetBy(dx: 1, dy: 1), transform: nil)
        }

        func fire() {
            let scale = CABasicAnimation(keyPath: "transform.scale")
            scale.fromValue = 0.55
            scale.toValue = 1.25
            scale.timingFunction = CAMediaTimingFunction(controlPoints: 0.2, 0.8, 0.3, 1)
            let fade = CABasicAnimation(keyPath: "opacity")
            fade.fromValue = 0.9
            fade.toValue = 0
            fade.timingFunction = CAMediaTimingFunction(name: .easeOut)
            let group = CAAnimationGroup()
            group.animations = [scale, fade]
            group.duration = 1.3
            // Scale around the centre.
            ring.anchorPoint = CGPoint(x: 0.5, y: 0.5)
            ring.position = CGPoint(x: bounds.midX, y: bounds.midY)
            ring.bounds = bounds
            ring.add(group, forKey: "ripple")
        }
    }
}

/// Soft, grade-tinted mesh behind the glass. Its colours cross-fade only when the grade changes.
struct AmbientBackground: View {
    var tint: Color
    @Environment(\.colorScheme) private var scheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let base = scheme == .dark ? Color(red: 0.06, green: 0.07, blue: 0.10) : Color(red: 0.95, green: 0.96, blue: 0.98)
        let strength = scheme == .dark ? 0.55 : 0.38
        let t = base.mix(with: tint, by: strength)
        let a = base.mix(with: Palette.accent, by: strength * 0.7)
        let v = base.mix(with: Palette.upload, by: strength * 0.45)

        MeshGradient(
            width: 3, height: 3,
            points: [
                [0, 0], [0.55, 0], [1, 0],
                [0, 0.45], [0.62, 0.38], [1, 0.55],
                [0, 1], [0.4, 1], [1, 1],
            ],
            colors: [
                t, base, a,
                base, base.mix(with: tint, by: strength * 0.35), base,
                v, base, t.mix(with: base, by: 0.4),
            ],
            smoothsColors: true
        )
        .animation(reduceMotion ? Motion.reduced : .smooth(duration: 1.2), value: tint)
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}
