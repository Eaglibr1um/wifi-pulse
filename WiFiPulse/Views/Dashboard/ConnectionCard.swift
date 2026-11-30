import SwiftUI

/// Every connection fact, in plain words first and jargon second.
struct ConnectionCard: View {
    @Environment(AppState.self) private var app

    var body: some View {
        if let s = app.snapshot {
            GlassCard("Connection", symbol: "wifi.router") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 200), spacing: 24, alignment: .topLeading)],
                          alignment: .leading, spacing: 14) {
                        cell("Network", info: nil) { Text(networkName(s)).lineLimit(1) }
                        cell("Security", info: .security) { security(s.security) }
                        cell("Band", info: .band) { Text(s.band?.label ?? "—") }
                        cell("Channel", info: s.isDFS ? .dfs : .channel) {
                            HStack(spacing: 6) {
                                Text(s.channel.map(String.init) ?? "—").monospacedDigit()
                                if s.isDFS { Tag("DFS", color: Palette.fair) }
                            }
                        }
                        cell("Width", info: .width) { Text(s.widthMHz.map { "\($0) MHz" } ?? "—") }
                        cell("Generation", info: .phy) {
                            HStack(spacing: 6) {
                                Text(s.generation ?? "—")
                                if let tech = s.phyMode?.technicalName {
                                    Text(tech).font(.caption).foregroundStyle(.tertiary)
                                }
                            }
                        }
                        cell("Link rate", info: .txRate) {
                            HStack(alignment: .firstTextBaseline, spacing: 3) {
                                Text("\(Int(s.txRateMbps))").numeric(s.txRateMbps)
                                Text("Mbps").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        cell("Router", info: .router) {
                            Text(app.routerAddress ?? "—").font(Typography.mono)
                        }
                        cell("Access point", info: .bssid) {
                            Text(s.bssid ?? (app.location.state == .authorized ? "—" : "Needs Location"))
                                .font(Typography.mono)
                                .lineLimit(1)
                        }
                        cell("Region", info: nil) { Text(s.countryCode ?? "—") }
                }
                Text("Coding rate (MCS) and spatial streams aren't available to apps through public macOS APIs, so they're not shown.")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func networkName(_ s: WiFiSnapshot) -> String {
        if let ssid = s.ssid { return ssid }
        return app.location.state == .authorized ? "Hidden" : "Needs Location"
    }

    private func cell(_ title: String, info: GlossaryTerm?, @ViewBuilder value: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                if let info { InfoTip(term: info) }
            }
            value()
                .font(.body.weight(.medium))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder private func security(_ kind: SecurityKind) -> some View {
        if kind.isEncrypted {
            Label(kind.label, systemImage: "lock.fill")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(.primary)
        } else {
            Label(kind.label, systemImage: "lock.open.trianglebadge.exclamationmark.fill")
                .labelStyle(.titleAndIcon)
                .foregroundStyle(Palette.poor)
                .symbolRenderingMode(.multicolor)
        }
    }
}

struct Tag: View {
    let text: String
    let color: Color
    init(_ text: String, color: Color) { self.text = text; self.color = color }

    var body: some View {
        Text(text)
            .font(.caption2.weight(.bold))
            .foregroundStyle(color)
            .padding(.horizontal, 5)
            .padding(.vertical, 1.5)
            .background(color.opacity(0.15), in: .rect(cornerRadius: 4))
    }
}
