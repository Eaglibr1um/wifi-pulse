import Foundation

/// Channel geometry. Channel numbers are in 5 MHz steps on every band, which lets us
/// draw all bands on one axis type: a 20 MHz channel spans 4 channel numbers.
enum ChannelMath {
    /// 5 GHz channels that require Dynamic Frequency Selection (radar avoidance).
    static func isDFS(_ channel: Int) -> Bool { (52...144).contains(channel) }

    /// Centre channel of a bonded (40/80/160 MHz) channel, given its primary 20 MHz channel.
    static func centerChannel(primary ch: Int, band: Band, widthMHz: Int) -> Double {
        let blocks = max(1, widthMHz / 20)
        guard blocks > 1 else { return Double(ch) }
        switch band {
        case .ghz2:
            // 2.4 GHz 40 MHz: secondary channel is above for low channels, below for high ones.
            return Double(ch <= 7 ? ch + 2 : ch - 2)
        case .ghz5:
            let base = ch >= 149 ? 149 : 36
            return alignedCenter(ch, base: base, blocks: blocks)
        case .ghz6:
            return alignedCenter(ch, base: 1, blocks: blocks)
        }
    }

    private static func alignedCenter(_ ch: Int, base: Int, blocks: Int) -> Double {
        let idx = max(0, (ch - base) / 4)
        let start = idx - idx % blocks
        return Double(base + start * 4) + Double(blocks - 1) * 2
    }

    /// Half the occupied span, in channel-number units (20 MHz ⇒ ±2).
    static func halfSpan(widthMHz: Int) -> Double { Double(max(20, widthMHz)) / 10 }

    /// Overlap (0…1) of two channel spans.
    static func overlap(c1: Double, h1: Double, c2: Double, h2: Double) -> Double {
        let lo = max(c1 - h1, c2 - h2), hi = min(c1 + h1, c2 + h2)
        guard hi > lo else { return 0 }
        return (hi - lo) / (2 * min(h1, h2))
    }

    /// Candidate 20 MHz primary channels worth recommending on a band.
    static func candidates(for band: Band, supported: Set<Int>) -> [Int] {
        let base: [Int] = switch band {
        case .ghz2: [1, 6, 11]
        case .ghz5: [36, 40, 44, 48, 52, 56, 60, 64, 100, 104, 108, 112, 116, 120, 124, 128, 132, 136, 140, 144, 149, 153, 157, 161, 165]
        case .ghz6: Array(stride(from: 1, through: 233, by: 4))
        }
        guard !supported.isEmpty else { return band == .ghz6 ? [] : base }
        return base.filter(supported.contains)
    }

    /// Ranks candidate channels by how crowded they are. Lower score = quieter.
    /// Each overlapping network adds weight proportional to how loud it is.
    static func quietestChannels(band: Band, networks: [ScannedNetwork], supported: Set<Int>, limit: Int = 3) -> [(channel: Int, score: Double)] {
        let onBand = networks.filter { $0.band == band }
        let scored = candidates(for: band, supported: supported).map { ch -> (Int, Double) in
            let score = onBand.reduce(0.0) { acc, n in
                let c = centerChannel(primary: n.channel, band: band, widthMHz: n.widthMHz)
                let o = overlap(c1: Double(ch), h1: 2, c2: c, h2: halfSpan(widthMHz: n.widthMHz))
                return acc + o * Double(max(0, n.rssi + 100))
            }
            // Prefer non-DFS on ties (avoids radar dropouts).
            let dfsPenalty = band == .ghz5 && isDFS(ch) ? 0.5 : 0
            return (ch, score + dfsPenalty)
        }
        return scored.sorted { $0.1 != $1.1 ? $0.1 < $1.1 : $0.0 < $1.0 }
            .prefix(limit).map { (channel: $0.0, score: $0.1) }
    }

    /// Visible x-range for a band's channel chart.
    static func axisRange(for band: Band) -> ClosedRange<Double> {
        switch band {
        case .ghz2: -1...16
        case .ghz5: 30...171
        case .ghz6: -3...97
        }
    }
}
