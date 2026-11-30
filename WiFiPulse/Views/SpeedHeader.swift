import SwiftUI

/// Always-visible header: health-tinted glyph, network name and big live ↓/↑ speeds.
struct SpeedHeader: View {
    @Environment(AppState.self) private var app
    @AppStorage(SettingsKey.speedUnit) private var unit: SpeedUnit = .megabits

    var body: some View {
        // Picks the richest layout that fits: everything on one line, then smaller numbers with a
        // compact unit toggle, then two lines (name above, speeds below).
        ViewThatFits(in: .horizontal) {
            oneLine(numberFont: Typography.bigNumber, segmentedUnits: true)
            oneLine(numberFont: Typography.number, segmentedUnits: false)
            twoLines
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .glassEffect(.regular, in: .rect(cornerRadius: 22))
    }

    private func oneLine(numberFont: Font, segmentedUnits: Bool) -> some View {
        HStack(spacing: 18) {
            WiFiGlyph(size: 26)
            nameBlock.frame(minWidth: 140, alignment: .leading)
            Spacer(minLength: 12)
            readouts(font: numberFont)
            unitControl(segmented: segmentedUnits)
        }
    }

    private var twoLines: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                WiFiGlyph(size: 20)
                nameBlock
                Spacer(minLength: 0)
                unitControl(segmented: false)
            }
            HStack(spacing: 16) {
                readouts(font: Typography.number)
                Spacer(minLength: 0)
            }
        }
    }

    private func readouts(font: Font) -> some View {
        HStack(spacing: 16) {
            SpeedReadout(direction: .down, bytesPerSecond: app.latestThroughput?.downBytesPerSecond,
                         pending: app.throughputPending, unit: unit, font: font)
            SpeedReadout(direction: .up, bytesPerSecond: app.latestThroughput?.upBytesPerSecond,
                         pending: app.throughputPending, unit: unit, font: font)
        }
    }

    @ViewBuilder private func unitControl(segmented: Bool) -> some View {
        if segmented {
            PillPicker(selection: $unit, size: .small) { u in
                .init(value: u, title: u.rawValue, help: "Show speeds in \(u == .megabits ? "megabits" : "megabytes") per second (⇧⌘U)")
            }
        } else {
            Button(unit.rawValue) { unit = unit.toggled }
                .buttonStyle(.pill(size: .small))
                .help("Switch to \(unit.toggled.rawValue) (⇧⌘U)")
        }
    }

    private var nameBlock: some View {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title3.weight(.semibold))
                    .lineLimit(1)
                    .contentTransition(.opacity)
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .contentTransition(.opacity)
            }
            .motion(.quick, value: title + subtitle)
    }

    private var title: String {
        switch app.status {
        case .noInterface: "No Wi-Fi hardware"
        case .poweredOff: "Wi-Fi is off"
        case .disconnected: "Not connected"
        case .connected:
            if let ssid = app.snapshot?.ssid { ssid }
            else if app.location.state != .authorized { "Wi-Fi network" }
            else { "Hidden network" }
        }
    }

    private var subtitle: String {
        guard app.status == .connected, let s = app.snapshot else {
            return app.status == .poweredOff ? "Turn Wi-Fi on in Control Centre" : "Waiting for a connection"
        }
        return [s.band?.label, s.channel.map { "Channel \($0)" }, s.generation].compactMap { $0 }.joined(separator: " · ")
    }
}

/// Wi-Fi symbol whose bars follow signal strength, tinted by grade, bouncing on reconnect.
struct WiFiGlyph: View {
    @Environment(AppState.self) private var app
    var size: CGFloat

    var body: some View {
        let connected = app.status == .connected
        let color = connected ? Palette.grade(app.overall?.grade) : Color.secondary
        let measuring = app.speedTest.isRunning || app.scan == .scanning

        Image(systemName: connected ? "wifi" : "wifi.slash", variableValue: connected ? signalFraction : 1)
            .font(.system(size: size, weight: .semibold))
            .foregroundStyle(color)
            .contentTransition(.symbolEffect(.replace))
            .symbolEffect(.bounce, value: app.reconnectCount)
            .symbolEffect(.variableColor.iterative.reversing, isActive: measuring)
            .frame(width: size * 2, height: size * 2)
            .background(color.opacity(0.14), in: .circle)
            .motion(.gentle, value: app.overall?.grade)
            .accessibilityLabel(connected ? "Wi-Fi signal \(app.overall?.grade.label ?? "")" : "Wi-Fi not connected")
    }

    private var signalFraction: Double {
        guard let rssi = app.displayRSSI ?? app.snapshot?.rssi else { return 0 }
        return min(max(Double(rssi + 90) / 45, 0.05), 1)
    }
}

private struct SpeedReadout: View {
    enum Direction { case down, up }

    let direction: Direction
    let bytesPerSecond: Double?
    let pending: Bool
    let unit: SpeedUnit
    var font: Font = Typography.bigNumber

    var body: some View {
        let formatted = SpeedFormatter.format(bytesPerSecond: bytesPerSecond ?? 0, unit: unit)
        let color = direction == .down ? Palette.download : Palette.upload

        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: direction == .down ? "arrow.down" : "arrow.up")
                .font(.system(size: 18, weight: .bold))
                .foregroundStyle(color)
                .alignmentGuide(.firstTextBaseline) { $0[.bottom] - 4 }

            if pending || bytesPerSecond == nil {
                Text("—")
                    .font(font)
                    .foregroundStyle(.tertiary)
                Text("updating…").font(.caption).foregroundStyle(.secondary)
            } else {
                Text(formatted.text)
                    .font(font)
                    .numeric(formatted.value)
                    .frame(minWidth: 56, alignment: .trailing)
                Text(formatted.unit)
                    .font(.callout.weight(.medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 44, alignment: .leading)
            }
        }
        .frame(minWidth: 132, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(direction == .down ? "Download" : "Upload")
        .accessibilityValue(pending ? "updating" : "\(formatted.text) \(formatted.unit)")
    }
}
