import SwiftUI

/// "What's wrong and what to do": at most three, ranked by impact.
struct InsightsCard: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var expanded: Insight.ID?

    var body: some View {
        GlassCard("Insights", symbol: "lightbulb.max") {
            VStack(spacing: 8) {
                if app.insights.isEmpty {
                    allGood
                } else {
                    ForEach(app.insights) { insight in
                        InsightRow(insight: insight, isExpanded: expanded == insight.id) {
                            withMotion(.standard, reduceMotion: reduceMotion) {
                                expanded = expanded == insight.id ? nil : insight.id
                            }
                        }
                        .transition(.asymmetric(insertion: .push(from: .top).combined(with: .opacity),
                                                removal: .opacity.combined(with: .scale(scale: 0.95))))
                    }
                }
            }
            .motion(.standard, value: app.insights.map(\.id))
        }
        .onAppear { expanded = app.insights.first?.id }
    }

    private var allGood: some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark.seal.fill")
                .font(.system(size: 30))
                .foregroundStyle(Palette.excellent.gradient)
                .symbolEffect(.bounce, value: app.insights.isEmpty)
            VStack(alignment: .leading, spacing: 2) {
                Text("All good").font(.headline)
                Text("Nothing here needs your attention.").font(.callout).foregroundStyle(.secondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 8)
        .transition(.blurReplace)
    }
}

private struct InsightRow: View {
    let insight: Insight
    let isExpanded: Bool
    let toggle: () -> Void
    @State private var hovering = false

    private var color: Color {
        switch insight.severity {
        case .critical: Palette.poor
        case .warning: Palette.fair
        case .tip: Palette.accent
        case .info: .secondary
        }
    }

    var body: some View {
        Button(action: toggle) {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 10) {
                    Image(systemName: insight.symbol)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(color)
                        .frame(width: 28, height: 28)
                        .background(color.opacity(0.15), in: .rect(cornerRadius: 8))
                    Text(insight.title)
                        .font(.callout.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.down")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 180 : 0))
                }
                if isExpanded {
                    Text(insight.detail)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.leading, 38)
                        .transition(.blurReplace.combined(with: .opacity))
                }
            }
            .padding(10)
            .background(.primary.opacity(hovering || isExpanded ? 0.06 : 0.0), in: .rect(cornerRadius: 12))
            .contentShape(.rect(cornerRadius: 12))
        }
        .buttonStyle(.plain)
        .onHover { h in withAnimation(Motion.quick) { hovering = h } }
        .accessibilityHint(isExpanded ? "Collapse" : "Show what to do")
    }
}
