import SwiftUI

/// The only animations the app uses. Everything goes through these tokens.
enum Motion {
    /// Small state flips: hovers, toggles, chips.
    static let quick = Animation.easeOut(duration: 0.2)
    /// Things that arrive or move: cards, results, expanding rows.
    static let standard = Animation.spring(duration: 0.45, bounce: 0.2)
    /// Values that glide: gauges, colours, numbers.
    static let gentle = Animation.smooth(duration: 0.6)

    /// Reduce Motion replacement: a short cross-fade, no travel or bounce.
    static let reduced = Animation.easeInOut(duration: 0.2)

    /// Delay between cards when a screen staggers in.
    static let staggerStep = 0.035

    enum Token { case quick, standard, gentle, numbers }

    static func animation(_ token: Token, reduceMotion: Bool) -> Animation? {
        if reduceMotion {
            // Numbers update instantly under Reduce Motion; everything else fades.
            return token == .numbers ? nil : reduced
        }
        return switch token {
        // Numbers change every second, so they use the short token: a 0.2 s roll instead of a
        // 0.6 s glide keeps the text-morph (rendered on the CPU) idle most of each second.
        case .quick, .numbers: quick
        case .standard: standard
        case .gentle: gentle
        }
    }
}

private struct MotionModifier<V: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let token: Motion.Token
    let value: V

    func body(content: Content) -> some View {
        content.animation(Motion.animation(token, reduceMotion: reduceMotion), value: value)
    }
}

/// Cards rise, sharpen and fade in, one after another.
private struct StaggeredAppear: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var shown = false
    let index: Int

    func body(content: Content) -> some View {
        content
            .opacity(shown ? 1 : 0)
            .offset(y: shown || reduceMotion ? 0 : 18)
            .scaleEffect(shown || reduceMotion ? 1 : 0.97, anchor: .top)
            .blur(radius: shown || reduceMotion ? 0 : 8)
            .onAppear {
                let animation = reduceMotion ? Motion.reduced : Motion.standard
                withAnimation(animation.delay(Double(index) * Motion.staggerStep)) { shown = true }
            }
    }
}

extension View {
    /// `.animation` with a motion token that respects Reduce Motion.
    func motion(_ token: Motion.Token, value: some Equatable) -> some View {
        modifier(MotionModifier(token: token, value: value))
    }

    func staggeredAppear(_ index: Int) -> some View {
        modifier(StaggeredAppear(index: index))
    }

    /// Numbers that glide between values and never jiggle in width.
    func numeric(_ value: Double) -> some View {
        self.monospacedDigit()
            .contentTransition(.numericText(value: value))
            .motion(.numbers, value: value)
    }
}

/// Runs `body` inside the right animation for the token.
@MainActor
func withMotion(_ token: Motion.Token, reduceMotion: Bool, _ body: () -> Void) {
    if let animation = Motion.animation(token, reduceMotion: reduceMotion) {
        withAnimation(animation, body)
    } else {
        body()
    }
}
