import CoreLocation
import Foundation

@MainActor
final class LocationProvider: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    var onLocationUpdate: ((Double, Double) -> Void)?

    private(set) var hasExactLocation: Bool = false

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyThreeKilometers
    }

    func requestLocation() {
        let status = manager.authorizationStatus
        switch status {
        case .notDetermined:
            manager.requestWhenInUseAuthorization()
        case .authorizedAlways:
            manager.requestLocation()
        default:
            break
        }
    }

    /// Fallback coordinates derived from the system timezone's longitude and mid-latitude.
    static func timezoneFallbackCoordinates(timeZone: TimeZone = .current) -> (latitude: Double, longitude: Double) {
        let hoursFromGMT = Double(timeZone.secondsFromGMT()) / 3600.0
        let approxLongitude = min(max(hoursFromGMT * 15.0, -180.0), 180.0)
        return (latitude: 40.0, longitude: approxLongitude)
    }

    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let status = manager.authorizationStatus
        Task { @MainActor in
            if status == .authorizedAlways {
                self.manager.requestLocation()
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let loc = locations.last else { return }
        let lat = loc.coordinate.latitude
        let lon = loc.coordinate.longitude
        Task { @MainActor in
            self.hasExactLocation = true
            self.onLocationUpdate?(lat, lon)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // Silently keep cached or timezone-based fallback coordinates.
    }
}
