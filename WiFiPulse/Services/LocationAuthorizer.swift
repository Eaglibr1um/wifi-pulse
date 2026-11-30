import AppKit
import CoreLocation
import Foundation
import Observation

/// macOS only reveals SSID/BSSID to apps with Location access. We never read the location itself.
@MainActor
@Observable
final class LocationAuthorizer: NSObject {
    enum State { case notDetermined, authorized, denied }

    private(set) var state: State = .notDetermined
    @ObservationIgnored private let manager = CLLocationManager()

    override init() {
        super.init()
        manager.delegate = self
        state = Self.map(manager.authorizationStatus)
    }

    func request() {
        manager.requestWhenInUseAuthorization()
    }

    func openSystemSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    private static func map(_ status: CLAuthorizationStatus) -> State {
        switch status {
        case .authorizedAlways, .authorized: .authorized
        case .denied, .restricted: .denied
        default: .notDetermined
        }
    }
}

extension LocationAuthorizer: CLLocationManagerDelegate {
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in self.state = Self.map(status) }
    }
}
