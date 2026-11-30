import Foundation

/// Something notable that happened to the connection while the window was open.
struct NetworkEvent: Sendable, Identifiable, Equatable {
    enum Kind: Sendable, Equatable {
        case connected, disconnected, roamed, bandChanged, channelChanged, networkChanged, wifiOff, wifiOn

        var symbol: String {
            switch self {
            case .connected: "wifi"
            case .disconnected: "wifi.slash"
            case .roamed: "arrow.triangle.swap"
            case .bandChanged: "dot.radiowaves.left.and.right"
            case .channelChanged: "slider.horizontal.3"
            case .networkChanged: "arrow.left.arrow.right.circle"
            case .wifiOff: "power"
            case .wifiOn: "power"
            }
        }

        var isProblem: Bool { self == .disconnected || self == .wifiOff }
    }

    let id = UUID()
    let date: Date
    let kind: Kind
    let title: String
    let detail: String?
}

/// Pure diffing of two snapshots into events. Unit-tested.
enum EventDetector {
    static func events(from old: WiFiSnapshot?, to new: WiFiSnapshot, at date: Date = .now) -> [NetworkEvent] {
        guard let old else { return [] }
        var out: [NetworkEvent] = []

        if old.isPoweredOn != new.isPoweredOn {
            out.append(.init(date: date, kind: new.isPoweredOn ? .wifiOn : .wifiOff,
                             title: new.isPoweredOn ? "Wi-Fi turned on" : "Wi-Fi turned off", detail: nil))
            return out
        }

        switch (old.isConnected, new.isConnected) {
        case (true, false):
            out.append(.init(date: date, kind: .disconnected, title: "Disconnected",
                             detail: old.ssid.map { "Lost \($0)" }))
            return out
        case (false, true):
            out.append(.init(date: date, kind: .connected, title: "Connected",
                             detail: [new.ssid, new.band?.label].compactMap { $0 }.joined(separator: " · ")))
            return out
        case (false, false):
            return out
        case (true, true):
            break
        }

        if let a = old.ssid, let b = new.ssid, a != b {
            out.append(.init(date: date, kind: .networkChanged, title: "Switched network", detail: "\(a) → \(b)"))
            return out
        }
        if let a = old.bssid, let b = new.bssid, a != b {
            out.append(.init(date: date, kind: .roamed, title: "Roamed to another access point",
                             detail: "\(a.suffix(8)) → \(b.suffix(8))"))
        }
        if let a = old.band, let b = new.band, a != b {
            out.append(.init(date: date, kind: .bandChanged, title: "Band changed", detail: "\(a.label) → \(b.label)"))
        } else if let a = old.channel, let b = new.channel, a != b {
            out.append(.init(date: date, kind: .channelChanged, title: "Channel changed", detail: "\(a) → \(b)"))
        }
        return out
    }
}
