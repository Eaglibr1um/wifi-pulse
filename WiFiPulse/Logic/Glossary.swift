import Foundation

/// Plain-English explainers behind every ⓘ.
enum GlossaryTerm: String, Identifiable, Sendable {
    case grade, rssi, noise, snr, band, channel, width, dfs, txRate, phy, security, bssid, router,
         throughput, routerPing, internetPing, jitter, bufferbloat, rpm, idleLatency, loadedLatency,
         channelMap, downloadSpeed, uploadSpeed, wifiScore

    var id: String { rawValue }

    var title: String {
        switch self {
        case .grade: "Overall grade"
        case .rssi: "Signal strength (RSSI)"
        case .noise: "Noise"
        case .snr: "Signal-to-noise (SNR)"
        case .band: "Band"
        case .channel: "Channel"
        case .width: "Channel width"
        case .dfs: "DFS channel"
        case .txRate: "Link rate"
        case .phy: "Wi-Fi generation"
        case .security: "Security"
        case .bssid: "Access point ID (BSSID)"
        case .router: "Router address"
        case .throughput: "Live speed"
        case .routerPing: "Router ping"
        case .internetPing: "Internet ping"
        case .jitter: "Jitter"
        case .bufferbloat: "Bufferbloat"
        case .rpm: "Responsiveness (RPM)"
        case .idleLatency: "Idle latency"
        case .loadedLatency: "Loaded latency"
        case .channelMap: "Channel map"
        case .downloadSpeed: "Download speed"
        case .uploadSpeed: "Upload speed"
        case .wifiScore: "Wi-Fi score"
        }
    }

    var plain: String {
        switch self {
        case .grade: "Your connection is only as good as its weakest part. We grade signal, noise and router delay, and show the worst one."
        case .rssi: "How loud the router sounds to your Mac. Closer to 0 is louder: −45 is great, −75 is faint."
        case .noise: "Background radio hiss from other devices. More negative is quieter."
        case .snr: "How much louder your router is than the hiss. Higher means a clearer signal and faster, steadier speeds."
        case .band: "Wi-Fi uses three radio bands. 2.4 GHz reaches far but is slow and crowded; 5 and 6 GHz are much faster at shorter range."
        case .channel: "Which lane of the airwaves you're on. Neighbours on the same lane share its capacity with you."
        case .width: "How wide that lane is. Wider is faster, but it's more likely to overlap with neighbours."
        case .dfs: "A lane shared with weather and aircraft radar. The router must leave it if radar appears, which can cause a brief dropout."
        case .txRate: "The top speed your Mac and router agreed on right now. It's the Wi-Fi link's ceiling, not your internet speed."
        case .phy: "The Wi-Fi standard in use. Newer generations are faster and cope better with crowded airwaves."
        case .security: "Whether traffic over the air is encrypted. Open networks let people nearby see anything not already encrypted."
        case .bssid: "The hardware ID of the specific router radio you're connected to. It changes when your Mac roams to another access point."
        case .router: "The local address of your router: the first stop for all your traffic."
        case .throughput: "What your Mac is actually sending and receiving right now, across all apps."
        case .routerPing: "How long the router takes to answer. This measures your Wi-Fi link alone: it should be a few milliseconds."
        case .internetPing: "How long a server on the internet takes to answer. This includes your Wi-Fi, your router and your internet provider."
        case .jitter: "How much the delay jumps around between pings. High jitter makes calls and games stutter even when speed is fine."
        case .bufferbloat: "Extra delay that builds up when the connection is busy, like a queue at the router. It makes everything feel laggy during downloads."
        case .rpm: "Round-trips per minute while the connection is loaded. It measures responsiveness: higher is snappier."
        case .idleLatency: "Delay to Apple's test server while nothing else is happening."
        case .loadedLatency: "Delay to the test server while the line is fully busy (the busier of download or upload). The closer to idle latency, the better."
        case .downloadSpeed: "How fast data reaches you: streaming, browsing, downloads. 25 Mbps covers HD video; 100+ is comfortable for a busy household."
        case .uploadSpeed: "How fast you can send data: video calls, uploads, cloud backups. Calls need about 3–10 Mbps."
        case .wifiScore: "One 0–100 rating per network, from its speed tests: download 30%, upload 20%, lag under load 20%, bufferbloat 15%, idle delay 15%. Each network uses the median of its tests, so one unlucky run doesn't sink it."
        case .channelMap: "Each hill is a nearby network, drawn across the channels it occupies. Taller means louder. Where hills overlap, networks share airtime."
        }
    }

    var technical: String? {
        switch self {
        case .rssi: "Received Signal Strength Indicator, in dBm."
        case .noise: "Noise floor, in dBm."
        case .snr: "RSSI minus noise, in dB."
        case .dfs: "Dynamic Frequency Selection: 5 GHz channels 52–144."
        case .txRate: "Last transmit PHY rate, in Mbps."
        case .phy: "802.11n = Wi-Fi 4, ac = Wi-Fi 5, ax = Wi-Fi 6/6E, be = Wi-Fi 7."
        case .jitter: "Mean absolute difference between consecutive round-trip times."
        case .bufferbloat: "Loaded latency minus idle latency."
        case .rpm: "From Apple's networkQuality tool."
        default: nil
        }
    }

    /// The grading scale shown in the explainer card, if this metric is graded.
    var scale: GradeScale? {
        switch self {
        case .rssi: .rssi
        case .snr: .snr
        case .routerPing: .routerPing
        case .internetPing: .internetPing
        case .jitter: .jitter
        case .bufferbloat: .bufferbloat
        case .idleLatency: .idleLatency
        case .loadedLatency: .loadedLatency
        case .rpm: .responsiveness
        case .downloadSpeed: .download
        case .uploadSpeed: .upload
        case .wifiScore: .score
        default: nil
        }
    }
}
