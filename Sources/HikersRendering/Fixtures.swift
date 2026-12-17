import CoreGraphics
import Foundation
import HikersCore

enum Fixtures {
    private static let palette: [Character: UInt32] = [
        "#": 0x21172b, "w": 0xfff7da, "o": 0xffad32, "y": 0xffdd67, "b": 0x9d4928, "d": 0x5d2a2a,
        "r": 0xef3740, "m": 0xa61f43, "a": 0x55f6df, "t": 0x15b8b7, "l": 0x2178ac, "s": 0x274166,
    ]
    private static func ink(_ key: Character) -> CGColor {
        let rgb = palette[key]!
        return CGColor(
            red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
            blue: Double(rgb & 255) / 255, alpha: 1)
    }
    static func stamp(_ rows: String) -> CGImage {
        let rows = rows.split(separator: "\n")
        let scale = 10
        let w = rows.map(\.count).max()! * scale, h = rows.count * scale
        let c = CGContext(
            data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: 4 * w,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        for (y, row) in rows.enumerated() {
            for (x, key) in row.enumerated() where key != "." {
                c.setFillColor(ink(key))
                c.fill(CGRect(x: x * scale, y: h - (y + 1) * scale, width: scale, height: scale))
            }
        }
        return c.makeImage()!
    }

    static let balloon = stamp(
        """
        ......######......
        ....##aaaaaa##....
        ...#awwwaaaaat#...
        ..#awwwaaaaaaat#..
        .#awwaaaaaaaattl#.
        .#awwaaaaaaaattl#.
        #awwtaaaaaaattlll#
        #aataaaaaaaattlll#
        #ataaaaaaaatttlll#
        #aaaaaaaaattttlls#
        #taaaaaatttttllls#
        .#tattttttttllls#.
        .#tttttttttlllls#.
        ..#llttttllllls#..
        ...#llllllllss#...
        ....##lssss#.#....
        ......#####.......
        .......#o#........
        ......#ytt#.......
        ......#####.......
        ........#.........
        """)
    static let coil = stamp(
        """
        .......########.....
        .....##yyyooyyo##...
        ....#yyoobbbooyoo#..
        ...#yoob####bbyyo#..
        ..#yoob#ooyy##oyob#.
        ..#yob#yyobbo#byob#.
        .#yoob#ob##bo#oyob#.
        .#yob#ob#..#oo#yob#.
        .#yob#ob#..#ob#yob#.
        .#yob#yo#..#ob#yob#.
        .#yob#oy####ob#yob#.
        .#yob#booyooob#yob#.
        .#yoob#bbbbb##yoob#.
        .#byoob#####byoob#..
        ..#boyoooyoyooob#...
        ...##bbooyooobb#....
        .....####oo###......
        ........#ob#........
        .......#yob#........
        ......#yob#.........
        ......####..........
        """)
    static let board = stamp(
        """
        ....................####.
        ...................#wrrm#
        ...................#rrmm#
        ..................#######
        .......###.....###yyyoob#
        ......#yay#.###yyyoobbb##
        ......#yt###yyyoobbb###..
        ..######yyyoobbb###......
        .#wrrmyyoobbb###.........
        .#rrmmobb##aa##..........
        .######..#attll#.........
        .........#attll#.........
        ........#atttlll#........
        .......###########.......
        """)
    static let chute = stamp(
        """
        .........#########.........
        ......###rrwwwwwrr###......
        ....##rrrwwwrrrwwwrrr##....
        ...#rrrwwwrrrrrrrwwwrrr#...
        ..#rrrwwwrrrrrrrrrwwwrrr#..
        .#rrrwwwrrrrrrrrrrrwwwrrr#.
        .#rrrwwwrrrrrrrrrrrwwwrrr#.
        #rrrwwwrrrrrrrrrrrrrwwwrrr#
        #mmmwwwmmmmmmmmmmmmmwwwmmm#
        ###ww###mm#######mm###ww###
        ...##...##.......##...##...
        """)

    static func line(_ c: CGContext, _ p: CGPoint, _ q: CGPoint, _ color: Character, _ width: CGFloat = 3) {
        c.setLineCap(.square)
        for (key, weight) in [(Character("#"), width + 3), (color, width)] {
            c.setStrokeColor(ink(key)); c.setLineWidth(weight)
            c.move(to: p); c.addLine(to: q); c.strokePath()
        }
    }

    static func sprite(_ image: CGImage, _ c: CGContext, _ p: CGPoint, _ height: Double) {
        let width = height * Double(image.width) / Double(image.height)
        c.saveGState()
        c.translateBy(x: p.x, y: p.y); c.scaleBy(x: 1, y: -1)
        c.draw(image, in: CGRect(x: -width / 2, y: 0, width: width, height: height))
        c.restoreGState()
    }

    static func drawGear(_ a: Actor, _ c: CGContext) {
        let p = a.position
        switch a.kind {
        case .rope:
            line(c, p, a.ropeEnd, "o", 3)
            for n in stride(from: 0.0, through: a.length, by: 24) {
                let q = p.offset(sin(a.angle) * n, cos(a.angle) * n)
                line(c, q.offset(-3, 0), q.offset(3, 0), "y", 3)
            }
            sprite(coil, c, p.offset(0, 4), 23)
        case .seesaw:
            let arm = Play.arm
            let center = a.pivot
            for x in [-13.0, 13] { line(c, center, p.offset(x, 0), "t", 7) }
            line(c, p.offset(-16, 0), p.offset(16, 0), "l", 5)
            line(c, a.seat(-arm), a.seat(arm), "b", 9)
            line(c, a.seat(-arm).offset(0, -2), a.seat(arm).offset(0, -2), "y", 3)
            line(c, center, center.offset(1, 0), "w", 6)
            for sign in [-1.0, 1] {
                let q = a.seat(arm * sign), grip = a.seat(arm * sign * 0.53)
                line(c, grip, grip.offset(0, -11), "o", 3)
                line(c, grip.offset(-4, -12), grip.offset(4, -12), "y", 3)
                line(c, q.offset(-sign * 14, -4), q.offset(0, -4), "r", 5)
            }
        default: break
        }
    }

    static func rig(_ a: Actor, _ c: CGContext, actors: [Actor]) {
        let p = a.position
        guard let peril = a.peril else { return }
        switch peril {
        case .hanging(let ground, _):
            line(c, p.offset(0, -44), ground.point, "y", 6)
        case .returning(let trip):
            let harness = p.offset(0, -34)
            switch trip.style {
            case .chute:
                let top = p.offset(0, -92)
                for x in [-57.0, -23, 23, 57] { line(c, harness, top.offset(x, 0), "w", 1) }
                sprite(chute, c, top, 51)
            case .balloons:
                for dx in [-17.0, 17] {
                    let q = p.offset(dx, -77 + dx * 0.32)
                    line(c, harness, q, "w", 1)
                    sprite(balloon, c, q, 48)
                }
            case .rescue:
                if let helper = actors.first(where: {
                    $0.id == trip.host && $0.visible && $0.action != .dangling && $0.floor != nil
                }) {
                    let hand = helper.center.offset(16 * helper.facing, -4)
                    let grip = a.center.offset(-14 * a.facing, -10)
                    let reel = min(1, max(0, 1 - trip.progress) * 9)
                    let end = hand.offset((grip.x - hand.x) * reel, (grip.y - hand.y) * reel)
                    line(c, hand, end, "y", 3)
                }
            case .souvenir:
                if let gift = trip.gift { sprite(Artwork.image(gift), c, p.offset(20, -10), 32) }
            default: break
            }
        default: break
        }
    }
}
