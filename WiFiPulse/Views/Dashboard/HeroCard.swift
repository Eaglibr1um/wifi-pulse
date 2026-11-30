import SwiftUI

/// "Is it OK?" before "what are the numbers?": the overall grade and why.
struct HeroCard: View {
    @Environment(AppState.self) private var app
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let overall = app.overall
        let grade = overall?.grade ?? .good
        let color = Palette.grade(overall?.grade)

        HStack(alignment: .center, spacing: 24) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 6) {
                    Text("Right now").eyebrow()
                    InfoTip(term: .grade)
                }

                HStack(spacing: 12) {
                    Image(systemName: grade.symbol)
                        .font(.system(size: 34, weight: .semibold))
                        .contentTransition(.symbolEffect(.replace))
                    Text(overall?.grade.label ?? "Measuring…")
                        .font(Typography.gradeWord)
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                        .contentTransition(.interpolate)
                }
                .foregroundStyle(color.gradient)
                .motion(.gentle, value: grade)

                Text(overall?.reason ?? "Taking the first readings")
                    .font(.title3)
                    .fixedSize(horizontal: false, vertical: true)
                    .id(overall?.reason)
                    .transition(.blurReplace)
                    .motion(.standard, value: overall?.reason)

                MetricChips(limiting: overall?.limitingMetric, overallGrade: overall?.grade)
                    .padding(.top, 4)
            }

            Spacer(minLength: 0)

            if widthClass != .compact {
                ZStack {
                    PulseRipple(trigger: app.pulseCount, color: color)
                    WiFiGlyph(size: 40)
                }
                .frame(width: 150, height: 150)
                .transition(.scale(scale: 0.8).combined(with: .opacity))
            }
        }
        .padding(widthClass == .compact ? 18 : 24)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .glassSurface(tint: color)
        .motion(.gentle, value: overall?.grade)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Overall \(grade.label). \(overall?.reason ?? "")")
    }
}

/// Small chips for each graded metric. The weakest link gets an outline.
private struct MetricChips: View {
    @Environment(AppState.self) private var app
    let limiting: Metric?
    let overallGrade: Grade?

    var body: some View {
        if let s = app.snapshot {
            FlowLayout(spacing: 8, lineSpacing: 8) {
                chip(.signal, "Signal", Grading.rssi(s.rssi))
                chip(.snr, "Clarity", Grading.snr(s.snr))
                if let p = app.latency.routerMs { chip(.routerPing, "Router", Grading.routerPing(p)) }
                if let j = app.latency.routerJitterMs { chip(.jitter, "Stability", Grading.jitter(j)) }
            }
        }
    }

    private func chip(_ metric: Metric, _ label: String, _ grade: Grade) -> some View {
        let isWeakest = metric == limiting && (overallGrade ?? .excellent) < .good
        return HStack(spacing: 5) {
            Image(systemName: grade.symbol).foregroundStyle(grade.color)
            Text(label)
        }
        .font(.caption.weight(.medium))
        .padding(.horizontal, 9)
        .padding(.vertical, 5)
        .background(.primary.opacity(0.06), in: .capsule)
        .overlay {
            Capsule().strokeBorder(grade.color, lineWidth: isWeakest ? 1.5 : 0)
        }
        .help(isWeakest ? "\(label) is the weakest link right now" : "\(label): \(grade.label)")
        .motion(.quick, value: grade)
        .accessibilityLabel("\(label) \(grade.label)\(isWeakest ? ", weakest link" : "")")
    }
}

/// RSSI ring gauge with SNR and noise beneath.
struct SignalCard: View {
    @Environment(AppState.self) private var app

    var body: some View {
        let s = app.snapshot
        let rssi = app.displayRSSI ?? s?.rssi ?? -100
        let grade = Grading.rssi(rssi)
        // −90 dBm (unusable) … −30 dBm (next to the router)
        let fraction = min(max(Double(rssi + 90) / 60, 0), 1)

        GlassCard("Signal", symbol: "antenna.radiowaves.left.and.right", info: .rssi, infoValue: Double(rssi)) {
            RingGauge(fraction: fraction) {
                VStack(spacing: 2) {
                    Text(grade.label)
                        .font(.title2.weight(.bold))
                        .foregroundStyle(grade.color)
                        .contentTransition(.interpolate)
                        .motion(.gentle, value: grade)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(rssi)")
                            .font(Typography.number)
                            .numeric(Double(rssi))
                        Text("dBm").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
            .frame(minWidth: 140, maxWidth: 175)
            .frame(maxWidth: .infinity)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Signal strength")
            .accessibilityValue("\(grade.label), \(rssi) dBm")

            HStack(spacing: 0) {
                miniStat("Clarity (SNR)", info: .snr, value: "\(s?.snr ?? 0) dB", number: Double(s?.snr ?? 0),
                         grade: Grading.snr(s?.snr ?? 0))
                Divider().frame(height: 34).padding(.horizontal, 12)
                miniStat("Noise", info: .noise, value: "\(s?.noise ?? 0) dBm", number: Double(s?.noise ?? 0),
                         grade: nil, caption: (s?.noise ?? 0) <= -90 ? "Quiet" : "Noisy")
            }
        }
    }

    private func miniStat(_ title: String, info: GlossaryTerm, value: String, number: Double,
                          grade: Grade?, caption: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(title).font(.caption).foregroundStyle(.secondary)
                InfoTip(term: info, value: number)
            }
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(value).font(.callout.weight(.semibold)).numeric(number)
                if let grade { GradePill(grade: grade, compact: true) }
                if let caption { Text(caption).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}
