import SwiftUI

/// The app's one segmented control: a soft capsule track with a teal pill for the selection and a
/// faint pill under the pointer. Each is a *single* shape that springs between segments, so moving
/// across the control or changing the selection glides instead of flickering.
/// Used for page tabs, units, bands and sort orders. VoiceOver sees selectable buttons.
struct PillPicker<Value: Hashable & Sendable>: View {
    struct Option {
        let value: Value
        let title: String
        var systemImage: String? = nil
        /// Small trailing count, e.g. "10" networks on a band.
        var badge: String? = nil
        var help: String? = nil
    }

    enum Size {
        case small, regular

        var font: Font { self == .small ? .callout.weight(.semibold) : .body.weight(.semibold) }
        var hPad: CGFloat { self == .small ? 12 : 16 }
        var vPad: CGFloat { self == .small ? 5 : 7 }
    }

    @Binding var selection: Value
    let options: [Option]
    var size: Size = .regular
    /// Icons only, title moves to the tooltip (narrow windows).
    var iconsOnly = false

    @State private var hovered: Value?
    @State private var frames: [Value: CGRect] = [:]
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private let space = "PillPicker"

    private var selectionSpring: Animation { reduceMotion ? Motion.reduced : .spring(duration: 0.42, bounce: 0.22) }
    private var hoverSpring: Animation { reduceMotion ? Motion.reduced : .spring(duration: 0.3, bounce: 0.12) }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options, id: \.value) { option in
                segment(option)
                    .onGeometryChange(for: CGRect.self) { $0.frame(in: .named(space)) } action: { frames[option.value] = $0 }
            }
        }
        .coordinateSpace(.named(space))
        .background(alignment: .topLeading) { indicators }
        // Hover is tracked across the whole track, so moving between segments is one change
        // (A → B) and the highlight slides rather than fading out and back in.
        .onContinuousHover(coordinateSpace: .named(space)) { phase in
            switch phase {
            case .active(let point):
                let target = options.first { frames[$0.value]?.insetBy(dx: -1, dy: -4).contains(point) == true }?.value
                if target != hovered { withAnimation(hoverSpring) { hovered = target } }
            case .ended:
                withAnimation(hoverSpring) { hovered = nil }
            }
        }
        .padding(3)
        .background(.primary.opacity(0.07), in: .capsule)
        .overlay(Capsule().strokeBorder(.primary.opacity(0.08), lineWidth: 1))
        .fixedSize()
        .accessibilityElement(children: .contain)
    }

    @ViewBuilder private var indicators: some View {
        ZStack(alignment: .topLeading) {
            if let h = hovered, h != selection, let r = frames[h] {
                Capsule()
                    .fill(.primary.opacity(0.1))
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
                    .transition(.opacity)
            }
            if let r = frames[selection] {
                Capsule()
                    .fill(LinearGradient(colors: [Palette.accentDeep, Palette.accentDeep.mix(with: Palette.accent, by: 0.45)],
                                         startPoint: .bottomLeading, endPoint: .topTrailing))
                    .overlay(Capsule().strokeBorder(.white.opacity(0.18), lineWidth: 0.5))
                    .shadow(color: Palette.accentDeep.opacity(0.45), radius: 6, y: 2)
                    .frame(width: r.width, height: r.height)
                    .offset(x: r.minX, y: r.minY)
                    .animation(selectionSpring, value: r)
            }
        }
        .allowsHitTesting(false)
    }

    private func segment(_ option: Option) -> some View {
        let isSelected = option.value == selection
        let isHovered = option.value == hovered
        return Button {
            guard !isSelected else { return }
            withAnimation(selectionSpring) { selection = option.value }
        } label: {
            HStack(spacing: 6) {
                if let symbol = option.systemImage {
                    Image(systemName: symbol).imageScale(.small)
                }
                if !iconsOnly || option.systemImage == nil {
                    Text(option.title).lineLimit(1)
                }
                if let badge = option.badge {
                    Text(badge)
                        .font(.caption2.weight(.bold).monospacedDigit())
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(isSelected ? AnyShapeStyle(.white.opacity(0.25)) : AnyShapeStyle(.primary.opacity(0.1)),
                                    in: .capsule)
                }
            }
            .font(size.font)
            .foregroundStyle(isSelected ? AnyShapeStyle(.white) : (isHovered ? AnyShapeStyle(.primary) : AnyShapeStyle(.secondary)))
            .padding(.horizontal, size.hPad)
            .padding(.vertical, size.vPad)
            .contentShape(.capsule)
        }
        .buttonStyle(PressScaleStyle())
        .help(option.help ?? (iconsOnly ? option.title : ""))
        .accessibilityLabel(option.title + (option.badge.map { ", \($0)" } ?? ""))
        .accessibilityAddTraits(isSelected ? [.isSelected] : [])
    }
}

/// A gentle press-down, shared by the app's custom controls.
struct PressScaleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.95 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.3), value: configuration.isPressed)
    }
}

extension PillPicker where Value: CaseIterable & Identifiable & Sendable, Value.AllCases: RandomAccessCollection {
    /// Convenience for enums: one option per case.
    init(selection: Binding<Value>, size: Size = .regular, iconsOnly: Bool = false,
         option: (Value) -> Option) {
        self.init(selection: selection, options: Value.allCases.map(option), size: size, iconsOnly: iconsOnly)
    }
}
