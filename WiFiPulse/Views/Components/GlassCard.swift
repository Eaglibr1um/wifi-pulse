import SwiftUI

/// The standard surface: Liquid Glass, generous padding, a header with an optional explainer.
struct GlassCard<Content: View, Accessory: View>: View {
    var title: String
    var symbol: String
    var info: GlossaryTerm?
    var infoValue: Double?
    var tint: Color?
    @ViewBuilder var accessory: Accessory
    @ViewBuilder var content: Content

    init(_ title: String, symbol: String, info: GlossaryTerm? = nil, infoValue: Double? = nil, tint: Color? = nil,
         @ViewBuilder accessory: () -> Accessory = { EmptyView() },
         @ViewBuilder content: () -> Content) {
        self.title = title
        self.symbol = symbol
        self.info = info
        self.infoValue = infoValue
        self.tint = tint
        self.accessory = accessory()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 8) {
                Label(title, systemImage: symbol)
                    .font(.headline)
                    .labelStyle(CardTitleLabelStyle())
                if let info { InfoTip(term: info, value: infoValue) }
                Spacer(minLength: 8)
                accessory
            }
            content
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .glassSurface(tint: tint)
    }
}

private struct CardTitleLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 7) {
            configuration.icon
                .foregroundStyle(.secondary)
                .imageScale(.medium)
            configuration.title
        }
    }
}

extension View {
    /// Liquid Glass with the app's corner radius, optionally tinted.
    func glassSurface(tint: Color? = nil, cornerRadius: CGFloat = 16) -> some View {
        let glass: Glass = tint.map { Glass.regular.tint($0.opacity(0.22)) } ?? .regular
        return glassEffect(glass, in: .rect(cornerRadius: cornerRadius))
    }
}

/// ⓘ button with the app's own explainer card. Hover opens it after a short pause and it stays
/// open while the pointer is over the icon or the card; a click pins it open or closes it.
struct InfoTip: View {
    let term: GlossaryTerm
    /// The current reading, if any: marked on the grade scale ("You: 279 ms").
    var value: Double? = nil

    @State private var shown = false
    @State private var pinned = false
    @State private var overIcon = false
    @State private var overCard = false
    @State private var pending: Task<Void, Never>?

    var body: some View {
        Button {
            pinned.toggle()
            shown = pinned
        } label: {
            Image(systemName: shown ? "info.circle.fill" : "info.circle")
                .imageScale(.small)
                .foregroundStyle(shown ? AnyShapeStyle(Palette.accent) : AnyShapeStyle(.tertiary))
                .scaleEffect(overIcon ? 1.15 : 1)
                .contentShape(.circle.inset(by: -4))
                .animation(Motion.quick, value: overIcon)
                .animation(Motion.quick, value: shown)
        }
        .buttonStyle(.plain)
        .onHover { overIcon = $0; reschedule() }
        .accessibilityLabel("About \(term.title)")
        .accessibilityHint("Shows what this means and what counts as good")
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            MetricExplainer(term: term, value: value)
                .onHover { overCard = $0; reschedule() }
        }
        .onChange(of: shown) { if !shown { pinned = false } }
    }

    /// Debounced so brushing past the icon doesn't flash the card.
    private func reschedule() {
        pending?.cancel()
        guard !pinned else { return }
        let wantOpen = overIcon || overCard
        pending = Task {
            try? await Task.sleep(for: wantOpen ? .milliseconds(350) : .milliseconds(250))
            guard !Task.isCancelled else { return }
            shown = overIcon || overCard
        }
    }
}

/// The explainer card: plain English first, then the grade scale with the reading marked.
struct MetricExplainer: View {
    let term: GlossaryTerm
    var value: Double?

    var body: some View {
        let grade = value.flatMap { v in term.scale.map { $0.grade(v) } }
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text(term.title).font(.headline)
                Spacer(minLength: 8)
                if let grade { GradePill(grade: grade, compact: true) }
            }
            Text(term.plain)
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let scale = term.scale {
                GradeScaleBar(scale: scale, value: value)
                    .padding(.top, 2)
            }
            if let technical = term.technical {
                Text(technical)
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(16)
        .frame(width: 340, alignment: .leading)
    }
}

/// Four coloured bands, worst → best, each labelled with its range. The band holding the current
/// reading is raised and carries a "You" marker, so colour is never the only signal.
struct GradeScaleBar: View {
    let scale: GradeScale
    var value: Double?

    var body: some View {
        let bands = Array(scale.bands.reversed())          // poor … excellent, left to right
        let current = value.map(scale.grade)
        VStack(alignment: .leading, spacing: 6) {
            Text("What the numbers mean").eyebrow()
            HStack(alignment: .top, spacing: 4) {
                ForEach(bands, id: \.grade) { band in
                    let isCurrent = band.grade == current
                    VStack(alignment: .leading, spacing: 5) {
                        ZStack(alignment: .bottom) {
                            if isCurrent, let value {
                                Text("You: \(Self.format(value)) \(scale.unit)")
                                    .font(.caption2.weight(.bold).monospacedDigit())
                                    .foregroundStyle(band.grade.color)
                                    .lineLimit(1)
                                    .fixedSize()
                                    .offset(y: -12)
                            }
                            Capsule()
                                .fill(band.grade.color.opacity(isCurrent ? 1 : 0.45))
                                .frame(height: isCurrent ? 8 : 5)
                        }
                        .frame(height: 22, alignment: .bottom)
                        Label(band.grade.label, systemImage: band.grade.symbol)
                            .labelStyle(.titleAndIcon)
                            .font(.caption.weight(isCurrent ? .bold : .medium))
                            .foregroundStyle(isCurrent ? band.grade.color : .primary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                        Text(band.range)
                            .font(.caption2.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(band.grade.label): \(band.range)\(isCurrent ? ", your reading" : "")")
                }
            }
        }
    }

    static func format(_ v: Double) -> String {
        abs(v) >= 10 ? String(Int(v.rounded())) : v.formatted(.number.precision(.fractionLength(1)))
    }
}

/// Grade word + symbol in a capsule.
struct GradePill: View {
    let grade: Grade
    var compact = false

    var body: some View {
        Label(grade.label, systemImage: grade.symbol)
            .font(compact ? .caption.weight(.semibold) : .callout.weight(.semibold))
            .foregroundStyle(grade.color)
            .padding(.horizontal, compact ? 7 : 10)
            .padding(.vertical, compact ? 3 : 5)
            .background(grade.color.opacity(0.14), in: .capsule)
            .contentTransition(.symbolEffect(.replace))
            .motion(.quick, value: grade)
            .accessibilityElement(children: .combine)
    }
}

/// Label/value row used inside cards.
struct StatRow<Value: View>: View {
    let label: String
    var info: GlossaryTerm?
    @ViewBuilder var value: Value

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(label)
                .foregroundStyle(.secondary)
            if let info { InfoTip(term: info) }
            Spacer(minLength: 12)
            value
                .multilineTextAlignment(.trailing)
        }
        .font(.callout)
        .accessibilityElement(children: .combine)
    }
}

/// Designed empty / error state.
struct EmptyStateView<Actions: View>: View {
    let symbol: String
    let title: String
    let message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 44, weight: .light))
                .foregroundStyle(.secondary)
                .symbolRenderingMode(.hierarchical)
            Text(title).font(.title2.weight(.semibold))
            Text(message)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            actions.padding(.top, 4)
        }
        .padding(40)
        .frame(maxWidth: .infinity)
        .glassSurface(cornerRadius: 22)
    }
}

extension EmptyStateView where Actions == EmptyView {
    init(symbol: String, title: String, message: String) {
        self.init(symbol: symbol, title: title, message: message) { EmptyView() }
    }
}
