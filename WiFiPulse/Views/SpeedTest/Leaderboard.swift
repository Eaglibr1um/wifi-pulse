import SwiftUI

/// Every saved speed test, rolled up per network into a ranked leaderboard. The best network by
/// Wi-Fi score is crowned at the top; rows expand to show (and edit or delete) individual tests.
struct LeaderboardSection: View {
    let store: SpeedTestStore
    let unit: SpeedUnit

    @Environment(\.widthClass) private var widthClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var sort: LeaderboardSort = .score
    @State private var expanded: Set<String> = []
    @State private var pendingDelete: NetworkStanding?
    @State private var confirmClear = false

    var body: some View {
        let standings = NetworkStanding.standings(from: store.tests)          // best first
        let ranks = Dictionary(uniqueKeysWithValues: standings.enumerated().map { ($1.id, $0 + 1) })

        GlassCard("Wi-Fi leaderboard", symbol: "trophy", info: .wifiScore, accessory: { actions }) {
            if standings.isEmpty {
                Text("Run a speed test on each Wi-Fi you use. Every result is saved here, scored, and ranked, so the best network rises to the top.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                VStack(alignment: .leading, spacing: 16) {
                    ChampionCard(standing: standings[0], isBest: standings.count > 1, unit: unit)

                    HStack {
                        Text("\(standings.count) network\(standings.count == 1 ? "" : "s") · \(store.tests.count) test\(store.tests.count == 1 ? "" : "s")")
                            .eyebrow()
                        Spacer(minLength: 8)
                        PillPicker(selection: $sort, size: .small) { s in .init(value: s, title: s.title) }
                    }

                    VStack(spacing: 4) {
                        columnHeader
                        ForEach(sort.sorted(standings)) { standing in
                            StandingRow(standing: standing, rank: ranks[standing.id] ?? 0, unit: unit,
                                        tests: tests(of: standing),
                                        isExpanded: expanded.contains(standing.id),
                                        toggle: { toggle(standing.id) },
                                        onDeleteNetwork: { pendingDelete = standing },
                                        onRename: { store.rename($0, to: $1) },
                                        onDeleteTest: { store.delete($0) })
                        }
                    }
                    .motion(.standard, value: sort)
                }
            }
        }
        .confirmationDialog("Delete \(pendingDelete?.name ?? "this network") and its \(pendingDelete?.count ?? 0) test\(pendingDelete?.count == 1 ? "" : "s")?",
                            isPresented: Binding(get: { pendingDelete != nil }, set: { if !$0 { pendingDelete = nil } })) {
            Button("Delete", role: .destructive) {
                if let s = pendingDelete { store.delete(s.testIDs) }
                pendingDelete = nil
            }
        } message: {
            Text("This can't be undone.")
        }
        .confirmationDialog("Delete all \(store.tests.count) saved tests?", isPresented: $confirmClear) {
            Button("Delete All", role: .destructive) { store.deleteAll() }
        } message: {
            Text("This can't be undone. Export a CSV first if you want a copy.")
        }
    }

    /// Labels aligned with `StandingRow`'s columns (medians across each network's tests).
    private var columnHeader: some View {
        HStack(spacing: 12) {
            Text("Rank").frame(width: 28, alignment: .center)
            Text("Network").frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)
            HStack(spacing: 4) {
                Text("Score")
                InfoTip(term: .wifiScore)
            }
            .frame(width: widthClass == .compact ? 70 : 150, alignment: .leading)
            Text("Download").frame(width: 88, alignment: .trailing)
            if widthClass != .compact {
                Text("Upload").frame(width: 88, alignment: .trailing)
                Text("Lag").frame(width: 64, alignment: .trailing).help("Latency while the line is busy")
            }
            Color.clear.frame(width: 14)   // delete button
            Color.clear.frame(width: 10)   // chevron
        }
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
    }

    /// Only built for expanded rows, newest first.
    private func tests(of standing: NetworkStanding) -> [SavedSpeedTest] {
        guard expanded.contains(standing.id) else { return [] }
        let ids = Set(standing.testIDs)
        return store.tests.filter { ids.contains($0.id) }
    }

    private func toggle(_ id: String) {
        withMotion(.standard, reduceMotion: reduceMotion) {
            if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
        }
    }

    @ViewBuilder private var actions: some View {
        HStack(spacing: 8) {
            Button { export() } label: { Label("Export CSV…", systemImage: "square.and.arrow.up") }
                .disabled(store.tests.isEmpty)
            Button { NSWorkspace.shared.activateFileViewerSelecting([store.fileURL]) } label: {
                Label("Show File", systemImage: "folder")
            }
            .disabled(store.tests.isEmpty)
            .help("Reveal the saved-tests file in Finder")
            Button { confirmClear = true } label: { Label("Clear All", systemImage: "trash") }
                .buttonStyle(.pill(.destructive, size: .small))
                .disabled(store.tests.isEmpty)
                .help("Delete every saved test")
        }
        .buttonStyle(.pill(size: .small))
        .labelStyle(widthClass == .compact ? AnyLabelStyle(.iconOnly) : AnyLabelStyle(.titleAndIcon))
    }

    private func export() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.nameFieldStringValue = "WiFi Pulse speed tests.csv"
        panel.canCreateDirectories = true
        let csv = store.csv()
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            do {
                try Data(csv.utf8).write(to: url, options: .atomic)
            } catch {
                let alert = NSAlert(error: error)
                alert.messageText = "Couldn't export the CSV"
                alert.runModal()
            }
        }
    }
}

/// Erases label styles so they can be chosen at runtime.
struct AnyLabelStyle: LabelStyle {
    private let make: (Configuration) -> AnyView
    init<S: LabelStyle>(_ style: S) { make = { AnyView(style.makeBody(configuration: $0)) } }
    func makeBody(configuration: Configuration) -> some View { make(configuration) }
}

// MARK: - Champion

enum Medal {
    static let gold = Color(red: 0.98, green: 0.78, blue: 0.30)
    static let silver = Color(red: 0.78, green: 0.80, blue: 0.84)
    static let bronze = Color(red: 0.86, green: 0.56, blue: 0.36)

    static func color(_ rank: Int) -> Color? {
        switch rank {
        case 1: gold
        case 2: silver
        case 3: bronze
        default: nil
        }
    }
}

private struct ChampionCard: View {
    let standing: NetworkStanding
    let isBest: Bool
    let unit: SpeedUnit
    @Environment(\.widthClass) private var widthClass

    var body: some View {
        let d = SpeedFormatter.format(bitsPerSecond: standing.downloadMbps * 1e6, unit: unit)
        let u = SpeedFormatter.format(bitsPerSecond: standing.uploadMbps * 1e6, unit: unit)
        HStack(spacing: 18) {
            ZStack {
                Circle().fill(Medal.gold.opacity(0.18))
                Image(systemName: "trophy.fill")
                    .font(.system(size: 26, weight: .semibold))
                    .foregroundStyle(LinearGradient(colors: [Medal.gold, Medal.bronze], startPoint: .top, endPoint: .bottom))
                    .symbolEffect(.bounce, value: standing.id)
            }
            .frame(width: 60, height: 60)

            VStack(alignment: .leading, spacing: 5) {
                Text(isBest ? "Best Wi-Fi" : "Your Wi-Fi so far").eyebrow()
                Text(standing.name)
                    .font(.title2.weight(.bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .contentTransition(.opacity)
                Text(summary).font(.callout).foregroundStyle(.secondary).lineLimit(2)
                HStack(spacing: 14) {
                    Label("\(d.text) \(d.unit)", systemImage: "arrow.down").foregroundStyle(Palette.download)
                    Label("\(u.text) \(u.unit)", systemImage: "arrow.up").foregroundStyle(Palette.upload)
                    if let l = standing.loadedLatencyMs {
                        Label("\(Int(l.rounded())) ms lag", systemImage: "flame")
                            .foregroundStyle(GradeScale.loadedLatency.grade(l).color)
                    }
                }
                .font(.callout.weight(.semibold).monospacedDigit())
                .labelStyle(.titleAndIcon)
            }

            Spacer(minLength: 8)

            if widthClass != .compact {
                RingGauge(fraction: standing.score / 100, lineWidth: 10, tickCount: 20) {
                    VStack(spacing: 0) {
                        Text("\(Int(standing.score))")
                            .font(.system(size: 30, weight: .bold, design: .rounded))
                            .numeric(standing.score)
                        Text("score").font(.caption2).foregroundStyle(.secondary)
                    }
                }
                .frame(width: 118, height: 118)
                .accessibilityLabel("Score \(Int(standing.score)) of 100")
            }
        }
        .padding(18)
        .background(
            LinearGradient(colors: [Medal.gold.opacity(0.14), Medal.gold.opacity(0.03)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: .rect(cornerRadius: 14))
        .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(Medal.gold.opacity(0.3), lineWidth: 1))
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        let strengths = standing.strengths
        let base = strengths.isEmpty ? "Highest overall score" : strengths.joined(separator: ", ").capitalizedFirst
        return base + " · \(standing.count) test\(standing.count == 1 ? "" : "s")"
            + (standing.places.isEmpty ? "" : " · \(standing.places.joined(separator: ", "))")
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}

// MARK: - Rows

private struct StandingRow: View {
    let standing: NetworkStanding
    let rank: Int
    let unit: SpeedUnit
    let tests: [SavedSpeedTest]
    let isExpanded: Bool
    let toggle: () -> Void
    let onDeleteNetwork: () -> Void
    let onRename: (SavedSpeedTest.ID, String) -> Void
    let onDeleteTest: (SavedSpeedTest.ID) -> Void

    @Environment(\.widthClass) private var widthClass
    @State private var hovering = false

    var body: some View {
        let d = SpeedFormatter.format(bitsPerSecond: standing.downloadMbps * 1e6, unit: unit)
        let u = SpeedFormatter.format(bitsPerSecond: standing.uploadMbps * 1e6, unit: unit)
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                RankBadge(rank: rank)
                VStack(alignment: .leading, spacing: 2) {
                    Text(standing.name).font(.body.weight(.semibold)).lineLimit(1)
                    Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
                .frame(minWidth: 120, maxWidth: .infinity, alignment: .leading)

                ScoreBar(score: standing.score)
                    .frame(width: widthClass == .compact ? 70 : 150)
                Text("\(d.text) \(d.unit)")
                    .frame(width: 88, alignment: .trailing)
                    .foregroundStyle(GradeScale.download.grade(standing.downloadMbps).color)
                if widthClass != .compact {
                    Text("\(u.text) \(u.unit)")
                        .frame(width: 88, alignment: .trailing)
                        .foregroundStyle(GradeScale.upload.grade(standing.uploadMbps).color)
                    Text(standing.loadedLatencyMs.map { "\(Int($0.rounded())) ms" } ?? "—")
                        .frame(width: 64, alignment: .trailing)
                        .foregroundStyle(standing.loadedLatencyMs.map { GradeScale.loadedLatency.grade($0).color } ?? .secondary)
                }
                Button(action: onDeleteNetwork) { Image(systemName: "trash") }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .opacity(hovering ? 1 : 0)
                    .help("Delete this network's tests")
                    .accessibilityLabel("Delete \(standing.name)")
                Image(systemName: "chevron.down")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
                    .rotationEffect(.degrees(isExpanded ? 180 : 0))
            }
            .font(.callout.monospacedDigit())
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .contentShape(.rect)
            .onTapGesture(perform: toggle)
            .accessibilityElement(children: .combine)
            .accessibilityAddTraits(.isButton)
            .accessibilityHint(isExpanded ? "Hide tests" : "Show tests")

            if isExpanded {
                VStack(spacing: 2) {
                    ForEach(tests) { test in
                        TestDetailRow(test: test, unit: unit, onRename: onRename, onDelete: onDeleteTest)
                    }
                }
                .padding(.horizontal, 12)
                .padding(.bottom, 10)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }
        }
        .background(.primary.opacity(hovering || isExpanded ? 0.06 : 0.03), in: .rect(cornerRadius: 12))
        .overlay {
            if let medal = Medal.color(rank), rank == 1 {
                RoundedRectangle(cornerRadius: 12).strokeBorder(medal.opacity(0.35), lineWidth: 1)
            }
        }
        .onHover { h in withAnimation(Motion.quick) { hovering = h } }
    }

    private var subtitle: String {
        var parts = ["\(standing.count) test\(standing.count == 1 ? "" : "s")",
                     "last \(standing.lastTested.formatted(.relative(presentation: .named)))"]
        if !standing.places.isEmpty { parts.append(standing.places.joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }
}

private struct RankBadge: View {
    let rank: Int

    var body: some View {
        let medal = Medal.color(rank)
        ZStack {
            Circle().fill(medal.map { AnyShapeStyle($0.gradient) } ?? AnyShapeStyle(.primary.opacity(0.08)))
            Text("\(rank)")
                .font(.callout.weight(.bold).monospacedDigit())
                .foregroundStyle(medal == nil ? AnyShapeStyle(.secondary) : AnyShapeStyle(.black.opacity(0.75)))
        }
        .frame(width: 28, height: 28)
        .accessibilityLabel("Rank \(rank)")
    }
}

/// Score as a filled track in its grade colour, with the number beside it.
private struct ScoreBar: View {
    let score: Double

    var body: some View {
        let grade = GradeScale.score.grade(score)
        HStack(spacing: 8) {
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(.primary.opacity(0.08))
                    Capsule().fill(grade.color.gradient)
                        .frame(width: max(6, geo.size.width * score / 100))
                }
            }
            .frame(height: 7)
            Text("\(Int(score))")
                .font(.callout.weight(.bold).monospacedDigit())
                .foregroundStyle(grade.color)
                .frame(width: 28, alignment: .trailing)
        }
        .help("Wi-Fi score \(Int(score)) of 100 (\(grade.label))")
    }
}

private struct TestDetailRow: View {
    let test: SavedSpeedTest
    let unit: SpeedUnit
    let onRename: (SavedSpeedTest.ID, String) -> Void
    let onDelete: (SavedSpeedTest.ID) -> Void

    @Environment(\.widthClass) private var widthClass
    @State private var draft = ""
    @State private var hovering = false
    @FocusState private var editing: Bool

    var body: some View {
        let d = SpeedFormatter.format(bitsPerSecond: test.downloadMbps * 1e6, unit: unit)
        let u = SpeedFormatter.format(bitsPerSecond: test.uploadMbps * 1e6, unit: unit)
        let score = WiFiScore.score(test)
        HStack(spacing: 12) {
            Text(test.date.formatted(.dateTime.day().month(.abbreviated).hour().minute()))
                .foregroundStyle(.secondary)
                .frame(width: 108, alignment: .leading)
            HStack(spacing: 4) {
                Image(systemName: "mappin").font(.caption2).foregroundStyle(.tertiary)
                TextField("Add a place", text: $draft)
                    .textFieldStyle(.plain)
                    .focused($editing)
                    .onSubmit { onRename(test.id, draft) }
                    .onExitCommand { draft = test.place; editing = false }
                    .onChange(of: editing) { if !editing { onRename(test.id, draft) } }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(.primary.opacity(editing ? 0.08 : 0), in: .rect(cornerRadius: 6))
            .frame(minWidth: 100, maxWidth: .infinity, alignment: .leading)
            .help("Where this test was taken, e.g. Home or Office. Press Esc to cancel.")
            Text("\(d.text) \(d.unit)").frame(width: 84, alignment: .trailing)
            if widthClass != .compact {
                Text("\(u.text) \(u.unit)").frame(width: 84, alignment: .trailing)
                Text(test.loadedLatencyMs.map { "\(Int($0.rounded())) ms" } ?? "—").frame(width: 60, alignment: .trailing)
            }
            Text("\(Int(score))")
                .font(.callout.weight(.bold).monospacedDigit())
                .foregroundStyle(GradeScale.score.grade(score).color)
                .frame(width: 30, alignment: .trailing)
                .help("Score for this test")
            Button { onDelete(test.id) } label: { Image(systemName: "trash") }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .opacity(hovering ? 1 : 0)
                .help("Delete this test")
                .accessibilityLabel("Delete test from \(test.date.formatted())")
        }
        .font(.callout.monospacedDigit())
        .foregroundStyle(.primary)
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(.primary.opacity(hovering ? 0.05 : 0), in: .rect(cornerRadius: 8))
        .onHover { h in withAnimation(Motion.quick) { hovering = h } }
        .onAppear { draft = test.place }
        .contextMenu { Button("Delete Test", role: .destructive) { onDelete(test.id) } }
    }
}
