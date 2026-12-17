import Foundation

struct SkyPlace: Equatable, Sendable {
    let latitude: Double
    let longitude: Double

    private static let cities: [String: SkyPlace] = {
        guard let url = Bundle.module.url(forResource: "Places", withExtension: "txt"),
            let list = try? String(contentsOf: url, encoding: .utf8)
        else { return [:] }
        var result = [String: SkyPlace]()
        for row in list.split(separator: "\n") where !row.hasPrefix("#") {
            let fields = row.split(separator: " ")
            guard fields.count == 3, let lat = Double(fields[1]), let lon = Double(fields[2]) else {
                continue
            }
            let place = SkyPlace(latitude: lat, longitude: lon)
            for name in fields[0].split(separator: ",") {
                result[String(name)] = place
            }
        }
        return result
    }()

    static func representative(_ zone: TimeZone, on date: Date) -> Self {
        // A fixed offset has no latitude. Use a twelve-hour day around local noon.
        cities[zone.identifier] ?? Self(latitude: 0, longitude: Double(zone.secondsFromGMT(for: date)) / 240)
    }
}

struct Sun: Equatable {
    let altitude: Double
    /// Project the daily arc onto the sky from east (0) to west (1).
    let westward: Double
    static let horizon = -0.833
    static let twilight = -6.0

    // Solar coordinates near J2000, then local hour angle in UTC. This also works on days
    // with no sunrise or no sunset. Never apply a civil UTC offset to the sun a second time.
    init(at date: Date, place: SkyPlace) {
        let rad = Double.pi / 180
        let days = date.timeIntervalSince1970 / 86_400 - 10_957.5
        let mean = (280.46 + 0.9856474 * days) * rad
        let anomaly = (357.528 + 0.9856003 * days) * rad
        let longitude = mean + (1.915 * sin(anomaly) + 0.020 * sin(2 * anomaly)) * rad
        let tilt = (23.439 - 0.0000004 * days) * rad
        let ascension = atan2(cos(tilt) * sin(longitude), cos(longitude))
        let declination = asin(sin(tilt) * sin(longitude))
        let angle = days * 2 * .pi + mean - ascension + place.longitude * rad
        let lat = place.latitude * rad
        let height = sin(lat) * sin(declination) + cos(lat) * cos(declination) * cos(angle)
        altitude = asin(max(-1, min(1, height))) / rad
        westward = (sin(angle) + 1) / 2
    }
}

struct Sky: Equatable {
    let sun: Sun
    let almanac: Almanac

    init(at date: Date, zone: TimeZone, place: SkyPlace? = nil) {
        sun = Sun(at: date, place: place ?? .representative(zone, on: date))
        almanac = Almanac(at: date, zone: zone)
    }
}
