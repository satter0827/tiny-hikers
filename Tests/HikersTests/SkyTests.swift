import Foundation
@testable import HikersUI
import Testing

private let tokyo = TimeZone(identifier: "Asia/Tokyo")!

private func date(_ year: Int, _ month: Int, _ day: Int, minutes: Int = 720) -> Date {
    Calendar(identifier: .gregorian).date(
        from: DateComponents(
            timeZone: tokyo, year: year,
            month: month, day: day, hour: minutes / 60, minute: minutes % 60))!
}

@Test func daylightMatchesJapaneseAlmanac() {
    // NAOJ tables, January 1 and June 21 (June 20 for Tokyo), local civil time.
    let sapporo = SkyPlace(latitude: 43.0667, longitude: 141.35)
    let naha = SkyPlace(latitude: 26.2167, longitude: 127.6667)
    let capital = SkyPlace.representative(tokyo, on: date(2026, 1, 1))
    #expect(abs(capital.latitude - 35.65) < 0.1)
    for (place, month, day, rise, set) in [
        (sapporo, 1, 1, 426, 970), (naha, 1, 1, 437, 1069), (capital, 1, 1, 411, 998),
        (sapporo, 6, 21, 235, 1158), (naha, 6, 21, 337, 1165), (capital, 6, 20, 265, 1140),
    ] {
        func sun(_ minute: Int) -> Sun { Sun(at: date(2026, month, day, minutes: minute), place: place) }
        #expect(sun(rise).westward < 0.5 && sun(set).westward > 0.5)
        #expect(sun(rise - 5).altitude < Sun.horizon && sun(rise + 5).altitude > Sun.horizon)
        #expect(sun(set - 5).altitude > Sun.horizon && sun(set + 5).altitude < Sun.horizon)
    }
    let pole = SkyPlace(latitude: 90, longitude: 0)
    #expect(Sun(at: date(2026, 6, 21), place: pole).altitude > 20)
    #expect(Sun(at: date(2026, 12, 21), place: pole).altitude < -20)
}

@Test func regionalTimeZoneNamesKeepTheirLatitude() throws {
    let winter = date(2026, 12, 21)
    func place(_ name: String) throws -> SkyPlace {
        let zone = try #require(TimeZone(identifier: name))
        return .representative(zone, on: winter)
    }
    for (alias, city) in [
        ("Asia/Calcutta", "Asia/Kolkata"), ("Europe/Kiev", "Europe/Kyiv"),
        ("Asia/Katmandu", "Asia/Kathmandu"), ("Japan", "Asia/Tokyo"),
        ("Iceland", "Atlantic/Reykjavik"), ("US/Pacific", "America/Los_Angeles"),
    ] {
        let old = try place(alias), current = try place(city)
        #expect(old == current, "\(alias)")
    }
    // Locations that now share civil time can have very different daylight.
    for (name, latitude) in [
        ("America/Yellowknife", 62.45), ("America/Montreal", 45.5),
        ("America/Coral_Harbour", 64.13), ("Atlantic/Jan_Mayen", 70.98),
        ("Pacific/Yap", 9.52),
    ] {
        let city = try place(name)
        #expect(abs(city.latitude - latitude) < 0.1, "\(name)")
    }
}

@Test func localDateAndSolarTimeAreIndependent() {
    let midnight = date(2027, 1, 1, minutes: 0)
    let ny = TimeZone(identifier: "America/New_York")!
    let place = SkyPlace.representative(ny, on: midnight)
    #expect(abs(place.latitude - 40.7) < 0.2)
    let newYear = Sky(at: midnight, zone: tokyo, place: place)
    let eve = Sky(at: midnight, zone: ny)
    #expect(newYear.sun == eve.sun)
    #expect(newYear.almanac.motif == .mochi && eve.almanac.motif == .noodles)
    #expect(Sky(at: midnight, zone: tokyo).sun.altitude < Sun.twilight)
    #expect(SkyPlace.representative(TimeZone(secondsFromGMT: 3600)!, on: midnight).longitude == 15)
    let spring = Date(timeIntervalSince1970: 1772953200)
    let before = Sky(at: spring.addingTimeInterval(-60), zone: ny)
    let after = Sky(at: spring, zone: ny)
    #expect(abs(before.sun.altitude - after.sun.altitude) < 0.26)
}

@Test func allWeeklyScenesAndCelebrations() {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = tokyo
    var weekly = Set<Motif>()
    var holidays = Set<Motif>()
    for year in 2026...2040 {
        var observed = Set<Motif>()
        var cursor = date(year, 1, 1)
        let end = date(year + 1, 1, 1)
        while cursor < end {
            let day = Almanac(at: cursor, zone: tokyo)
            weekly.insert(day.weekly)
            if let event = day.festival, event.today { observed.insert(event.motif) }
            cursor = calendar.date(byAdding: .day, value: 1, to: cursor)!
        }
        holidays.formUnion(observed)
        #expect(observed.count == 15)
    }
    #expect(weekly.count == 48)
    #expect(Set(Motif.allCases).subtracting(holidays.union(weekly)) == [.bean, .strawberry])
}

@Test func festivalBoundariesAndMovableDates() {
    func day(_ m: Int, _ d: Int, _ y: Int = 2026) -> Almanac { Almanac(at: date(y, m, d), zone: tokyo) }
    #expect(day(1, 3).motif == .mochi && day(1, 4).festival == nil)
    #expect(day(1, 31, 2029).motif == .mask && day(2, 2, 2029).festival?.today == true)
    #expect(day(2, 3, 2029).festival == nil && day(2, 3).motif == .mask)
    #expect(day(2, 29, 2028).next == .shoot && day(2, 29, 2028).transition == 0.8)
    #expect(day(5, 10).motif == .carnation && day(6, 21).motif == .rose)
    #expect(day(7, 5).festival?.today == false && day(7, 7).festival?.today == true)
    #expect(day(7, 8).festival == nil)
    #expect(day(9, 25).motif == .dumplings && day(9, 27).festival == nil)
    #expect(day(10, 7, 2033).motif == .dumplings && day(10, 7, 2041).festival == nil)
    #expect(day(12, 21).festival == nil && day(12, 22).motif == .cake)
    #expect(day(12, 25).festival?.today == true && day(12, 26).festival == nil)
    #expect(day(12, 30).festival == nil && day(12, 31).motif == .noodles)
    #expect([1, 8, 15, 22].map { day(4, $0).motif } == [.cherry, .sakura, .petals, .leaves])
}
