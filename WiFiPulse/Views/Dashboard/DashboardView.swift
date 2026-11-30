import SwiftUI

struct DashboardView: View {
    @Environment(AppState.self) private var app
    @Environment(\.widthClass) private var widthClass
    @Environment(\.contentWidth) private var width

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                LocationBanner()

                switch app.status {
                case .connected:
                    if app.snapshot != nil { cards }
                case .disconnected:
                    EmptyStateView(symbol: "wifi.exclamationmark", title: "Not connected",
                                   message: "Your Mac's Wi-Fi is on but not joined to a network. Pick one from Control Centre and this dashboard will fill in by itself.")
                        .staggeredAppear(0)
                case .poweredOff:
                    EmptyStateView(symbol: "wifi.slash", title: "Wi-Fi is off",
                                   message: "WiFi Pulse only watches; it never changes your settings. Turn Wi-Fi on and it'll start measuring straight away.") {
                        Button("Open Wi-Fi Settings") {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.wifi-settings-extension")!)
                        }
                        .buttonStyle(.pill)
                    }
                    .staggeredAppear(0)
                case .noInterface:
                    EmptyStateView(symbol: "questionmark.circle", title: "No Wi-Fi hardware found",
                                   message: "This Mac doesn't report a Wi-Fi interface. If you use an adapter, plug it in.")
                        .staggeredAppear(0)
                }
            }
            .padding(widthClass == .compact ? 14 : 20)
            .frame(maxWidth: 1400)
            .frame(maxWidth: .infinity)
            .motion(.standard, value: app.status)
        }
        .pageScroll()
    }

    // MARK: Responsive layout
    //  wide     │ main column + side column (hero|signal, chart|latency, connection|insights)
    //  regular  │ full-width hero, signal+latency side by side, chart, insights+connection stacked
    //  compact  │ one column, everything full width

    private var sideWidth: CGFloat { min(380, max(300, width * 0.33)) }

    /// Equal-height row: `fixedSize` lets the tallest card set the height and the rest stretch.
    private func pair(@ViewBuilder _ content: () -> some View) -> some View {
        let horizontal = widthClass >= .regular
        let layout = horizontal ? AnyLayout(HStackLayout(alignment: .top, spacing: 16)) : AnyLayout(VStackLayout(spacing: 16))
        return layout { content() }
            .fixedSize(horizontal: false, vertical: true)
    }

    private var cards: some View {
        GlassEffectContainer(spacing: 16) {
            VStack(spacing: 16) {
                switch widthClass {
                case .wide:
                    pair {
                        HeroCard().staggeredAppear(0)
                        SignalCard().frame(width: sideWidth).staggeredAppear(1)
                    }
                    pair {
                        SpeedChartCard().staggeredAppear(2)
                        LatencyCard().frame(width: sideWidth).staggeredAppear(3)
                    }
                    pair {
                        ConnectionCard().staggeredAppear(4)
                        InsightsCard().frame(width: sideWidth).staggeredAppear(5)
                    }
                case .regular, .compact:
                    HeroCard().staggeredAppear(0)
                    pair {
                        SignalCard().staggeredAppear(1)
                        LatencyCard().staggeredAppear(2)
                    }
                    SpeedChartCard().staggeredAppear(3)
                    InsightsCard().staggeredAppear(4)
                    ConnectionCard().staggeredAppear(5)
                }
            }
            .motion(.standard, value: widthClass)
        }
    }
}

/// Explains why the network name is missing and offers the fix.
struct LocationBanner: View {
    @Environment(AppState.self) private var app
    @AppStorage("locationBannerDismissed") private var dismissed = false

    var body: some View {
        if app.location.state != .authorized && !dismissed && app.status == .connected && !AppState.isDemo {
            ViewThatFits(in: .horizontal) {
                banner(stacked: false)
                banner(stacked: true)
            }
            .padding(16)
            .glassSurface(tint: Palette.accent)
            .transition(.move(edge: .top).combined(with: .opacity))
        }
    }

    @ViewBuilder private func banner(stacked: Bool) -> some View {
        let layout = stacked ? AnyLayout(VStackLayout(alignment: .leading, spacing: 12)) : AnyLayout(HStackLayout(spacing: 14))
        layout {
            HStack(spacing: 14) {
                Image(systemName: "location.circle.fill")
                    .font(.system(size: 28))
                    .foregroundStyle(Palette.accent)
                    .symbolRenderingMode(.hierarchical)
                VStack(alignment: .leading, spacing: 2) {
                    Text("See your network's name").font(.headline)
                    Text("macOS only shows Wi-Fi names to apps with Location access. WiFi Pulse never reads, stores or sends where you are.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(minWidth: stacked ? nil : 360, alignment: .leading)
            if !stacked { Spacer(minLength: 0) }
            HStack(spacing: 10) {
                if app.location.state == .denied {
                    Button("Open Settings") { app.location.openSystemSettings() }
                        .buttonStyle(.pill)
                } else {
                    Button("Allow…") { app.location.request() }
                        .buttonStyle(.pill(.prominent))
                }
                Button {
                    dismissed = true
                } label: {
                    Image(systemName: "xmark").imageScale(.small)
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss")
            }
        }
    }
}

