import SwiftUI

enum AppSection: String, CaseIterable, Identifiable {
    case dashboard, speedTest, nearby, history, events

    var id: String { rawValue }

    var title: String {
        switch self {
        case .dashboard: "Overview"
        case .speedTest: "Speed Test"
        case .nearby: "Nearby"
        case .history: "History"
        case .events: "Events"
        }
    }

    var symbol: String {
        switch self {
        case .dashboard: "gauge.with.dots.needle.67percent"
        case .speedTest: "speedometer"
        case .nearby: "dot.radiowaves.left.and.right"
        case .history: "chart.xyaxis.line"
        case .events: "list.bullet.rectangle.portrait"
        }
    }

    /// ⌘1 … ⌘5
    var shortcut: KeyEquivalent { KeyEquivalent(Character("\(Self.allCases.firstIndex(of: self)! + 1)")) }
}

/// One full-width page. Sections are tabs in the toolbar, not a sidebar, so the content gets the
/// whole window and nothing crowds the traffic-light buttons.
struct RootView: View {
    @Environment(AppState.self) private var app
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isVisible = false
    @State private var width: CGFloat = 1000

    var body: some View {
        @Bindable var app = app

        page
            .id(app.section)
            .transition(.opacity.combined(with: .scale(scale: 0.99)))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .safeAreaInset(edge: .top, spacing: 0) {
                SpeedHeader()
                    .padding(.horizontal, width < 640 ? 14 : 20)
                    .padding(.top, 4)
                    .padding(.bottom, 6)
                    .background(alignment: .top) { HeaderScrim(tint: Palette.grade(app.overall?.grade)) }
            }
            .background { AmbientBackground(tint: Palette.grade(app.overall?.grade)) }
            .toolbar {
                ToolbarItem(placement: .principal) {
                    SectionTabs(selection: $app.section, iconsOnly: width < 700)
                }
                .sharedBackgroundVisibility(.hidden)
                ToolbarItem(placement: .primaryAction) {
                    LiveStatus()
                }
                .sharedBackgroundVisibility(.hidden)
            }
            .toolbar(removing: .title)
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
            .navigationTitle(app.section.title)   // still used for the Window menu and accessibility
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
            .environment(\.contentWidth, width)
            .environment(\.widthClass, WidthClass(width: width))
            .animation(Motion.animation(.quick, reduceMotion: reduceMotion), value: app.section)
            // The minimum size lives on the NSWindow (see WindowVisibilityReader).
            .background(WindowVisibilityReader { isVisible = $0 })
            // The ONE place sampling starts. SwiftUI cancels it when visibility flips or the window closes.
            .task(id: isVisible) {
                guard isVisible else { return }
                await app.run()
            }
    }

    @ViewBuilder private var page: some View {
        switch app.section {
        case .dashboard: DashboardView()
        case .speedTest: SpeedTestView()
        case .nearby: NearbyView()
        case .history: HistoryView()
        case .events: EventLogView()
        }
    }
}

/// Segmented tabs in the toolbar. Narrow windows show icons only (with tooltips).
private struct SectionTabs: View {
    @Environment(AppState.self) private var app
    @Binding var selection: AppSection
    var iconsOnly: Bool

    var body: some View {
        PillPicker(selection: $selection, size: .small, iconsOnly: iconsOnly) { section in
            .init(value: section, title: section.title, systemImage: iconsOnly ? section.symbol : nil,
                  badge: section == .events && !app.events.isEmpty ? "\(app.events.count)" : nil,
                  help: "\(section.title) (⌘\(String(section.shortcut.character)))")
        }
    }

}

/// "● Live" / "Paused" in the toolbar.
private struct LiveStatus: View {
    @Environment(AppState.self) private var app

    var body: some View {
        HStack(spacing: 6) {
            Circle()
                .fill(app.isSampling ? Palette.excellent : Color.secondary)
                .frame(width: 7, height: 7)
            Text(app.isSampling ? "Live" : "Paused")
                .font(.callout.weight(.medium))
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 8)
        .help("Measures only while this window is visible. Only pings and speed tests leave your Mac.")
        .accessibilityElement(children: .combine)
    }
}

/// A soft, progressive scrim behind the toolbar and sticky header: content scrolling up blurs and
/// dims gradually, with no hard line, and fully clears 48 pt below the header.
private struct HeaderScrim: View {
    var tint: Color
    @Environment(\.colorScheme) private var scheme

    private static let overhang: CGFloat = 48

    var body: some View {
        let base = scheme == .dark ? Color(red: 0.06, green: 0.07, blue: 0.10) : Color(red: 0.95, green: 0.96, blue: 0.98)
        let fade = LinearGradient(stops: [
            .init(color: .black, location: 0),
            .init(color: .black, location: 0.55),
            .init(color: .black.opacity(0.6), location: 0.75),
            .init(color: .clear, location: 1),
        ], startPoint: .top, endPoint: .bottom)

        GeometryReader { geo in
            ZStack {
                Rectangle().fill(.ultraThinMaterial)
                base.mix(with: tint, by: 0.12).opacity(scheme == .dark ? 0.55 : 0.45)
            }
            .mask(fade)
            .frame(height: geo.size.height + Self.overhang)
            .ignoresSafeArea(edges: .top)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
