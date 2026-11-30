import SwiftUI

/// Session log of disconnects, roams and channel changes. Cleared when the app quits.
struct EventLogView: View {
    @Environment(AppState.self) private var app

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                if app.events.isEmpty {
                    EmptyStateView(symbol: "checkmark.circle",
                                   title: "Nothing's happened yet",
                                   message: "Disconnects, roams between access points and channel changes appear here while this window is open. Quiet is good.")
                        .staggeredAppear(0)
                } else {
                    GlassCard("This session", symbol: "list.bullet.rectangle.portrait", accessory: {
                        Button { app.clearEvents() } label: { Label("Clear", systemImage: "trash") }
                            .buttonStyle(.pill(.destructive, size: .small))
                    }) {
                        VStack(spacing: 0) {
                            ForEach(Array(app.events.enumerated()), id: \.element.id) { index, event in
                                EventRow(event: event, isLast: index == app.events.count - 1)
                                    .transition(.push(from: .top).combined(with: .opacity))
                            }
                        }
                    }
                    .staggeredAppear(0)
                }
            }
            .padding(20)
            .motion(.standard, value: app.events.map(\.id))
        }
        .pageScroll()
    }
}

private struct EventRow: View {
    let event: NetworkEvent
    let isLast: Bool

    var body: some View {
        let color = event.kind.isProblem ? Palette.poor : (event.kind == .connected ? Palette.excellent : Palette.accent)
        HStack(alignment: .top, spacing: 14) {
            // Timeline spine
            VStack(spacing: 0) {
                Image(systemName: event.kind.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(color)
                    .frame(width: 28, height: 28)
                    .background(color.opacity(0.15), in: .circle)
                if !isLast {
                    Rectangle().fill(.primary.opacity(0.1)).frame(width: 1.5).frame(maxHeight: .infinity)
                }
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(event.title).font(.callout.weight(.semibold))
                if let detail = event.detail {
                    Text(detail).font(.callout.monospaced()).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 4)
            Spacer()
            Text(event.date, format: .dateTime.hour().minute().second())
                .font(.callout.monospacedDigit())
                .foregroundStyle(.secondary)
                .padding(.top, 4)
        }
        .padding(.bottom, isLast ? 0 : 14)
        .accessibilityElement(children: .combine)
    }
}
