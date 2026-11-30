import SwiftUI

/// Width classes for the detail column, measured once in `RootView` and shared via the
/// environment so every screen makes the same layout decisions at the same breakpoints.
enum WidthClass: Int, Comparable, Sendable {
    /// Single column. Narrow window or a big sidebar.
    case compact
    /// Two-up pairs, full-width hero.
    case regular
    /// Main column plus a side column.
    case wide

    init(width: CGFloat) {
        switch width {
        case ..<640: self = .compact
        case ..<1000: self = .regular
        default: self = .wide
        }
    }

    static func < (l: WidthClass, r: WidthClass) -> Bool { l.rawValue < r.rawValue }
}

extension EnvironmentValues {
    @Entry var widthClass: WidthClass = .wide
    /// Usable width of the detail column, in points.
    @Entry var contentWidth: CGFloat = 1000
}

/// The smallest window that still shows a useful dashboard (enforced on the NSWindow).
enum WindowMetrics {
    static let minContentSize = CGSize(width: 760, height: 560)
}

/// Lays children out left to right, wrapping onto new lines when they run out of room.
struct FlowLayout: Layout {
    var spacing: CGFloat = 8
    var lineSpacing: CGFloat = 8

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let rows = arrange(width: proposal.width ?? .infinity, subviews: subviews)
        let height = rows.map(\.height).reduce(0, +) + lineSpacing * CGFloat(max(rows.count - 1, 0))
        let width = rows.map(\.width).max() ?? 0
        return CGSize(width: proposal.width.map { min($0, width) } ?? width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var y = bounds.minY
        for row in arrange(width: bounds.width, subviews: subviews) {
            var x = bounds.minX
            for index in row.indices {
                let size = subviews[index].sizeThatFits(.unspecified)
                subviews[index].place(at: CGPoint(x: x, y: y + (row.height - size.height) / 2), proposal: .unspecified)
                x += size.width + spacing
            }
            y += row.height + lineSpacing
        }
    }

    private struct Row { var indices: [Int] = []; var width: CGFloat = 0; var height: CGFloat = 0 }

    private func arrange(width: CGFloat, subviews: Subviews) -> [Row] {
        var rows: [Row] = [Row()]
        for (i, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let needed = rows[rows.count - 1].indices.isEmpty ? size.width : rows[rows.count - 1].width + spacing + size.width
            if needed > width, !rows[rows.count - 1].indices.isEmpty {
                rows.append(Row())
            }
            var row = rows[rows.count - 1]
            row.width = row.indices.isEmpty ? size.width : row.width + spacing + size.width
            row.height = max(row.height, size.height)
            row.indices.append(i)
            rows[rows.count - 1] = row
        }
        return rows.filter { !$0.indices.isEmpty }
    }
}

extension View {
    /// Every page's scroll view. The system's top edge effect is hidden because `HeaderScrim`
    /// (behind the sticky header) draws a smoother, taller fade than macOS's default band.
    func pageScroll() -> some View {
        scrollEdgeEffectHidden(true, for: .top)
    }
}
