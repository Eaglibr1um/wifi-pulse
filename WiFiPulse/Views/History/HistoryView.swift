import Charts
import SwiftUI

/// Signal and speed since the window opened. In memory only; cleared on quit.
struct HistoryView: View {
    @Environment(AppState.self) private var app
    @AppStorage(SettingsKey.speedUnit) private var unit: SpeedUnit = .megabits

    var body: some View {
        let points = Self.downsample(app.history, to: 240)

        ScrollView {
            if app.history.count < 3 {
                EmptyStateView(symbol: "chart.xyaxis.line", title: "History builds up while you watch",
                               message: "Every second this window is open adds a point. Nothing is saved to disk; it's cleared when you quit.")
                    .padding(20)
            } else {
                GlassEffectContainer(spacing: 16) {
                    VStack(spacing: 16) {
                        SummaryRow(history: app.history, events: app.events.count, unit: unit)
                            .staggeredAppear(0)
                        GlassCard("Signal", symbol: "antenna.radiowaves.left.and.right", info: .rssi) {
                            SignalHistoryChart(points: points).frame(height: 200)
                        }
                        .staggeredAppear(1)
                        GlassCard("Speed", symbol: "arrow.up.arrow.down", info: .throughput) {
                            SpeedHistoryChart(points: points, unit: unit).frame(height: 200)
                        }
                        .staggeredAppear(2)
                    }
                    .padding(20)
                }
            }
        }
        .pageScroll()
    }

    /// Bucket-averages a long series so charts stay fast however long the window stays open.
    static func downsample(_ points: [HistoryPoint], to target: Int) -> [HistoryPoint] {
        guard points.count > target else { return points }
        let size = Int((Double(points.count) / Double(target)).rounded(.up))
        return stride(from: 0, to: points.count, by: size).map { start in
            let bucket = points[start..<min(start + size, points.count)]
            let rssis = bucket.compactMap(\.rssi)
            return HistoryPoint(
                id: bucket.first!.id, date: bucket.first!.date,
                rssi: rssis.isEmpty ? nil : rssis.reduce(0, +) / rssis.count,
                downBytesPerSecond: bucket.map(\.downBytesPerSecond).reduce(0, +) / Double(bucket.count),
                upBytesPerSecond: bucket.map(\.upBytesPerSecond).reduce(0, +) / Double(bucket.count))
        }
    }
}

private struct SummaryRow: View {
    let history: [HistoryPoint]
    let events: Int
    let unit: SpeedUnit

    var body: some View {
        let duration = (history.last?.date ?? .now).timeIntervalSince(history.first?.date ?? .now)
        let avg = history.map(\.downBytesPerSecond).reduce(0, +) / Double(max(history.count, 1))
        let peak = history.map(\.downBytesPerSecond).max() ?? 0
        let weakest = history.compactMap(\.rssi).min()
        let a = SpeedFormatter.format(bytesPerSecond: avg, unit: unit)
        let p = SpeedFormatter.format(bytesPerSecond: peak, unit: unit)

        LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 14)], spacing: 14) {
            tile("Watched for", Duration.seconds(duration).formatted(.units(allowed: [.hours, .minutes, .seconds], width: .abbreviated, maximumUnitCount: 2)), "clock")
            tile("Average down", "\(a.text) \(a.unit)", "arrow.down")
            tile("Peak down", "\(p.text) \(p.unit)", "arrow.up.to.line")
            tile("Weakest signal", weakest.map { "\($0) dBm" } ?? "—", "antenna.radiowaves.left.and.right.slash")
            tile("Events", "\(events)", "list.bullet")
        }
    }

    private func tile(_ title: String, _ value: String, _ symbol: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: symbol).font(.caption).foregroundStyle(.secondary)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
                .contentTransition(.numericText())
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glassSurface()
        .accessibilityElement(children: .combine)
    }
}

private struct SignalHistoryChart: View {
    let points: [HistoryPoint]

    var body: some View {
        Chart {
            ForEach([(-50, Grade.excellent), (-60, .good), (-70, .fair)], id: \.0) { threshold, grade in
                RuleMark(y: .value("Threshold", threshold))
                    .foregroundStyle(grade.color.opacity(0.45))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .annotation(position: .top, alignment: .trailing, spacing: 2) {
                        Text(grade.label).font(.caption2).foregroundStyle(grade.color)
                    }
            }
            ForEach(points) { p in
                if let rssi = p.rssi {
                    AreaMark(x: .value("Time", p.date), yStart: .value("Floor", -95), yEnd: .value("Signal", rssi))
                        .foregroundStyle(LinearGradient(colors: [Palette.excellent.opacity(0.35), Palette.excellent.opacity(0.0)],
                                                        startPoint: .top, endPoint: .bottom))
                        .interpolationMethod(.monotone)
                    LineMark(x: .value("Time", p.date), y: .value("Signal", rssi))
                        .foregroundStyle(Palette.excellent)
                        .interpolationMethod(.monotone)
                }
            }
        }
        .chartYScale(domain: -95 ... -25)
        .chartYAxis {
            AxisMarks(position: .leading, values: [-90, -70, -50, -30]) { v in
                AxisGridLine().foregroundStyle(.primary.opacity(0.06))
                AxisValueLabel { if let i = v.as(Int.self) { Text("\(i) dBm") } }
            }
        }
    }
}

private struct SpeedHistoryChart: View {
    let points: [HistoryPoint]
    let unit: SpeedUnit

    private func v(_ bytes: Double) -> Double { unit == .megabits ? bytes * 8 / 1_000_000 : bytes / 1_000_000 }

    var body: some View {
        Chart {
            ForEach(points) { p in
                AreaMark(x: .value("Time", p.date), y: .value("Down", v(p.downBytesPerSecond)),
                         series: .value("Dir", "Download"), stacking: .unstacked)
                    .foregroundStyle(Palette.download.opacity(0.25))
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Time", p.date), y: .value("Down", v(p.downBytesPerSecond)), series: .value("Dir", "Download"))
                    .foregroundStyle(Palette.download)
                    .interpolationMethod(.monotone)
                LineMark(x: .value("Time", p.date), y: .value("Up", v(p.upBytesPerSecond)), series: .value("Dir", "Upload"))
                    .foregroundStyle(Palette.upload)
                    .interpolationMethod(.monotone)
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading) { value in
                AxisGridLine().foregroundStyle(.primary.opacity(0.06))
                AxisValueLabel { if let d = value.as(Double.self) { Text("\(d.formatted(.number.precision(.significantDigits(1...3)))) \(unit.rawValue)") } }
            }
        }
    }
}
