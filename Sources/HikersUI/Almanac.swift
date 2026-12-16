import Foundation

enum Motif: CaseIterable {
    case flake, snow, snowman, thaw, bud, plum, blossom, whiteEye
    case shoot, dandelion, butterfly, cherryBud, cherry, sakura, petals, leaves
    case sprout, swallow, clover, tree, drops, hydrangea, snail, rainbow
    case morningGlory, chime, summerCloud, sunflower, sail, fireworks, goldfish, dragonfly
    case highCloud, grass, cricket, cosmos, acorn, chestnut, maple, leaf
    case ginkgo, crimson, falling, wind, frost, pine, lights, crystal
    case mochi, mask, chocolate, diamond, candy, carp, carnation, rose, bamboo
    case peak, dumplings, pumpkin, longCandy, cake, noodles
    case bean, strawberry
}

struct Almanac: Equatable {
    struct Festival: Equatable {
        let motif: Motif
        let today: Bool
    }

    private static let months: [[Motif]] = [
        [.flake, .snow, .snowman, .thaw],
        [.bud, .plum, .blossom, .whiteEye],
        [.shoot, .dandelion, .butterfly, .cherryBud],
        [.cherry, .sakura, .petals, .leaves],
        [.sprout, .swallow, .clover, .tree],
        [.drops, .hydrangea, .snail, .rainbow],
        [.morningGlory, .chime, .summerCloud, .sunflower],
        [.sail, .fireworks, .goldfish, .dragonfly],
        [.highCloud, .grass, .cricket, .cosmos],
        [.acorn, .chestnut, .maple, .leaf],
        [.ginkgo, .crimson, .falling, .wind],
        [.frost, .pine, .lights, .crystal],
    ]

    // Japanese observances. Month and day follow the local civil date in every language.
    private static let fixed: [Int: Motif] = [
        214: .chocolate, 303: .diamond, 314: .candy, 505: .carp, 707: .bamboo,
        811: .peak, 1031: .pumpkin, 1115: .longCandy, 1224: .cake, 1225: .cake,
    ]
    // NAOJ Koyomi: Setsubun and the 15th night of the eighth lunar month.
    // For 2033 use the month containing the autumnal equinox.
    private static let movable: [Int: (february: Int, moon: Int)] = [
        2026: (3, 925), 2027: (3, 915), 2028: (3, 1003), 2029: (2, 922), 2030: (3, 912),
        2031: (3, 1001), 2032: (3, 919), 2033: (2, 1007), 2034: (3, 927), 2035: (3, 916),
        2036: (3, 1004), 2037: (2, 924), 2038: (3, 913), 2039: (3, 1002), 2040: (3, 921),
    ]

    let month: Int
    let day: Int
    let seed: Int
    let festival: Festival?
    let weekly: Motif
    let next: Motif
    let transition: Double
    var motif: Motif { festival?.motif ?? weekly }

    init(at date: Date, zone: TimeZone) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = zone
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        month = parts.month!
        day = parts.day!
        seed = parts.year! * 10_000 + month * 100 + day
        weekly = Self.months[month - 1][min(3, (day - 1) / 7)]
        next = Self.months[month % 12][0]
        let remaining = calendar.range(of: .day, in: .month, for: date)!.count - day
        transition = max(0, 1 - Double(remaining + 1) / 5)
        festival = Self.event(date, in: calendar)
    }

    private static func event(_ date: Date, in calendar: Calendar) -> Festival? {
        for offset in 0...2 {
            guard let target = calendar.date(byAdding: .day, value: offset, to: date) else { continue }
            let parts = calendar.dateComponents(
                [.year, .month, .day, .weekday, .weekdayOrdinal], from: target)
            let key = parts.month! * 100 + parts.day!
            var mark = fixed[key]
            if let dates = movable[parts.year!] {
                if key == 200 + dates.february { mark = .mask }
                if key == dates.moon { mark = .dumplings }
            }
            if parts.weekday == 1 {
                if parts.month == 5 && parts.weekdayOrdinal == 2 { mark = .carnation }
                if parts.month == 6 && parts.weekdayOrdinal == 3 { mark = .rose }
            }
            if offset == 0 {
                if (101...103).contains(key) { mark = .mochi }
                if key == 1231 { mark = .noodles }
            }
            if let mark { return Festival(motif: mark, today: offset == 0) }
        }
        return nil
    }
}
