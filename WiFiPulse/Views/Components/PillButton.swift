import SwiftUI

/// The app's button: the same capsule language as `PillPicker`.
/// - `.regular`: soft track capsule that brightens on hover.
/// - `.prominent`: the teal pill, for the main action on a screen.
/// - `.destructive`: neutral until hovered, then warns in red.
struct PillButtonStyle: ButtonStyle {
    enum Kind { case regular, prominent, destructive }
    enum Size { case small, regular, large }

    var kind: Kind = .regular
    var size: Size = .regular

    func makeBody(configuration: Configuration) -> some View {
        PillButtonBody(configuration: configuration, kind: kind, size: size)
    }
}

private struct PillButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let kind: PillButtonStyle.Kind
    let size: PillButtonStyle.Size

    @State private var hovering = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        configuration.label
            .font(font)
            .foregroundStyle(foreground)
            .padding(.horizontal, hPad)
            .padding(.vertical, vPad)
            .background { background }
            .contentShape(.capsule)
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(kind == .prominent && hovering ? 0.06 : 0)
            .opacity(isEnabled ? 1 : 0.4)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
            .animation(Motion.quick, value: hovering)
            .onHover { hovering = $0 && isEnabled }
    }

    private var font: Font {
        switch size {
        case .small: .callout.weight(.semibold)
        case .regular: .body.weight(.semibold)
        case .large: .title3.weight(.semibold)
        }
    }

    private var hPad: CGFloat { size == .small ? 12 : (size == .regular ? 16 : 26) }
    private var vPad: CGFloat { size == .small ? 5 : (size == .regular ? 7 : 11) }

    private var foreground: AnyShapeStyle {
        switch kind {
        case .prominent: AnyShapeStyle(.white)
        case .destructive: hovering ? AnyShapeStyle(Palette.poor) : AnyShapeStyle(.secondary)
        case .regular: hovering ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)
        }
    }

    @ViewBuilder private var background: some View {
        switch kind {
        case .prominent:
            Capsule()
                .fill(LinearGradient(colors: [Palette.accentDeep, Palette.accentDeep.mix(with: Palette.accent, by: 0.45)],
                                     startPoint: .bottomLeading, endPoint: .topTrailing))
                .overlay(Capsule().strokeBorder(.white.opacity(0.2), lineWidth: 0.5))
                .shadow(color: Palette.accentDeep.opacity(hovering ? 0.6 : 0.4), radius: hovering ? 10 : 6, y: 2)
        case .regular, .destructive:
            let tint: Color = kind == .destructive && hovering ? Palette.poor : .primary
            Capsule()
                .fill(tint.opacity(hovering ? 0.13 : 0.07))
                .overlay(Capsule().strokeBorder(tint.opacity(hovering ? 0.2 : 0.08), lineWidth: 1))
        }
    }
}

extension ButtonStyle where Self == PillButtonStyle {
    static var pill: PillButtonStyle { PillButtonStyle() }
    static func pill(_ kind: PillButtonStyle.Kind = .regular, size: PillButtonStyle.Size = .regular) -> PillButtonStyle {
        PillButtonStyle(kind: kind, size: size)
    }
}
