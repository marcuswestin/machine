import CoreLocation
import SwiftUI

@MainActor
final class HomeLocation: NSObject, ObservableObject, @preconcurrency CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private let key = "actions.home"
    @Published private(set) var configured = false
    @Published var status = ""
    private var saving = false
    private var location: CLLocation?

    override init() {
        super.init()
        configured = home != nil
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyHundredMeters
    }

    private var home: CLLocation? {
        guard let point = UserDefaults.standard.array(forKey: key) as? [Double], point.count == 2 else { return nil }
        return CLLocation(latitude: point[0], longitude: point[1])
    }

    func markHome() {
        saving = true
        status = "Locating…"
        if manager.authorizationStatus == .notDetermined { manager.requestWhenInUseAuthorization() }
        else { request() }
    }

    func clear() {
        saving = false
        UserDefaults.standard.removeObject(forKey: key)
        configured = false
        status = ""
    }

    private func request() {
        if manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways {
            manager.requestLocation()
        } else {
            status = "Allow location access in Settings."
            saving = false
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if saving && manager.authorizationStatus != .notDetermined { request() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let point = locations.last, point.horizontalAccuracy >= 0 else { return }
        location = point
        if saving {
            saving = false
            guard point.horizontalAccuracy <= 100 else { status = "Location is too imprecise. Try again."; return }
            UserDefaults.standard.set([point.coordinate.latitude, point.coordinate.longitude], forKey: key)
            configured = true
            status = "Home saved on this iPhone."
        }
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        saving = false
        status = error.localizedDescription
    }

    func atHome() async -> Bool {
        guard let home, manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways else { return false }
        if location.map({ abs($0.timestamp.timeIntervalSinceNow) > 30 }) ?? true {
            manager.requestLocation()
            for _ in 0..<10 {
                if let location, abs(location.timestamp.timeIntervalSinceNow) < 30 { break }
                try? await Task.sleep(for: .milliseconds(100))
            }
        }
        guard let point = location, abs(point.timestamp.timeIntervalSinceNow) < 30 else { return false }
        return point.distance(from: home) + point.horizontalAccuracy <= 150
    }
}

struct HomeLocationView: View {
    @ObservedObject var location: HomeLocation
    var body: some View {
        Button(location.configured ? "Update home location" : "Set current location as home") { location.markHome() }
        if location.configured { Button("Clear home location", role: .destructive) { location.clear() } }
        if !location.status.isEmpty { Text(location.status).font(.caption) }
    }
}
