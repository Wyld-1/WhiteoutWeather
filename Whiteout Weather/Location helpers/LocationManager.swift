/* LocationManager.swift
 * Whiteout Weather
 *
 * Finds the phone once, to about a kilometer, and always ends in an answer:
 * found, denied, or gave up.
 */

internal import CoreLocation
import Observation

@MainActor @Observable
final class LocationManager: NSObject, @MainActor CLLocationManagerDelegate {
    enum State: Equatable { case idle, locating, found, denied, failed }

    private(set) var state: State = .idle
    private(set) var coordinate: CLLocationCoordinate2D?
    @ObservationIgnored var onFix: ((CLLocationCoordinate2D) -> Void)?

    @ObservationIgnored private let manager = CLLocationManager()
    @ObservationIgnored private var timeout: Task<Void, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
        if [.denied, .restricted].contains(manager.authorizationStatus) { state = .denied }
    }

    func locate() {
        switch manager.authorizationStatus {
        case .notDetermined:
            state = .locating
            manager.requestWhenInUseAuthorization()
        case .denied, .restricted:
            state = .denied
        default:
            // A fix from the last half hour is plenty for a forecast.
            if let last = manager.location, -last.timestamp.timeIntervalSinceNow < 1800 { accept(last) }
            if coordinate == nil { state = .locating }
            manager.startUpdatingLocation()
            timeout?.cancel()
            timeout = Task { [weak self] in
                try? await Task.sleep(for: .seconds(10))
                guard !Task.isCancelled, let self else { return }
                self.manager.stopUpdatingLocation()
                if self.state == .locating { self.state = .failed }
            }
        }
    }

    private func accept(_ location: CLLocation) {
        coordinate = location.coordinate
        state = .found
        onFix?(location.coordinate)
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let location = locations.last, -location.timestamp.timeIntervalSinceNow < 300 else { return }
        manager.stopUpdatingLocation()
        timeout?.cancel()
        accept(location)
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // "Unknown" only means not yet. The timeout covers it.
        if (error as? CLError)?.code == .locationUnknown { return }
        manager.stopUpdatingLocation()
        timeout?.cancel()
        if coordinate == nil { state = .failed }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        switch manager.authorizationStatus {
        case .denied, .restricted: state = .denied
        case .authorizedWhenInUse, .authorizedAlways: if state != .idle, state != .found { locate() }
        default: break
        }
    }
}
