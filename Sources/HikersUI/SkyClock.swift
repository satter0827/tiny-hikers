import CoreLocation
import Foundation
import Observation

/// The wall clock can jump independently of the monotonic clock used for physics.
@MainActor @Observable final class SkyClock: NSObject, @preconcurrency CLLocationManagerDelegate {
    private(set) var sky: Sky
    private(set) var unavailable = false
    private var place: SkyPlace?
    private var zone: TimeZone
    @ObservationIgnored private var minute: Int
    @ObservationIgnored private var manager: CLLocationManager?
    @ObservationIgnored private var requesting = false
    @ObservationIgnored private var awaitingPermission = false
    private let fixed: Date?

    init(date: Date = .now, zone: TimeZone = .current, fixed: Date? = nil) {
        let time = fixed ?? date
        self.fixed = fixed
        self.zone = zone
        minute = Self.minuteOf(time)
        sky = Sky(at: time, zone: zone)
        super.init()
    }

    private static func minuteOf(_ date: Date) -> Int { Int(floor(date.timeIntervalSince1970 / 60)) }

    func tick(_ date: Date) {
        guard fixed == nil, minute != Self.minuteOf(date) else { return }
        refresh(date)
    }

    private func refresh(_ date: Date = .now) {
        let time = fixed ?? date
        minute = Self.minuteOf(time)
        sky = Sky(at: time, zone: zone, place: place)
    }

    func activate(local: Bool, zone: TimeZone, userInitiated: Bool = false) {
        if local, let manager, self.zone == zone, !unavailable {
            refresh()
            update(manager)
            return
        }
        stop()
        self.zone = zone
        unavailable = false
        refresh()
        guard local else { return }
        guard fixed == nil else { unavailable = true; return }
        let source = CLLocationManager()
        manager = source
        source.desiredAccuracy = kCLLocationAccuracyReduced
        source.delegate = self
        if source.authorizationStatus == .notDetermined && userInitiated {
            awaitingPermission = true
            source.requestWhenInUseAuthorization()
        } else {
            update(source)
        }
    }

    func stop() {
        manager?.delegate = nil
        manager?.stopUpdatingLocation()
        manager = nil
        requesting = false
        awaitingPermission = false
        place = nil
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        guard manager === self.manager else { return }
        update(manager)
    }

    private func update(_ source: CLLocationManager) {
        if awaitingPermission && source.authorizationStatus == .notDetermined { return }
        awaitingPermission = false
        switch source.authorizationStatus {
        case .authorizedWhenInUse, .authorizedAlways:
            guard !requesting && place == nil else { return }
            requesting = true
            source.requestLocation()
        default:
            fallback()
        }
    }

    private func fallback() {
        place = nil
        requesting = false
        unavailable = true
        refresh()
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard manager === self.manager, requesting else { return }
        guard let last = locations.last, let next = Self.approximate(last, at: .now) else {
            fallback(); return
        }
        requesting = false
        unavailable = false
        place = next
        refresh()
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        if manager === self.manager { fallback() }
    }

    static func approximate(_ location: CLLocation, at now: Date) -> SkyPlace? {
        let maximumAge = 15.0 * 60
        let coordinate = location.coordinate
        guard location.horizontalAccuracy >= 0, CLLocationCoordinate2DIsValid(coordinate),
            abs(location.timestamp.timeIntervalSince(now)) <= maximumAge
        else { return nil }
        // Even if the user grants full accuracy, retain only tenths of a degree in memory.
        return SkyPlace(
            latitude: (coordinate.latitude * 10).rounded() / 10,
            longitude: (coordinate.longitude * 10).rounded() / 10)
    }
}
