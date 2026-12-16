import CoreGraphics
import Foundation
import HikersCore

typealias Point = (Double, Double)

struct Ink {
    let c: CGContext
    let dark = 0x30292a

    func color(_ rgb: Int, _ alpha: Double = 1) -> CGColor {
        CGColor(
            srgbRed: Double(rgb >> 16) / 255, green: Double(rgb >> 8 & 255) / 255,
            blue: Double(rgb & 255) / 255, alpha: alpha)
    }

    func draw(_ path: CGPath, _ fill: Int, _ edge: Int? = nil, _ width: Double = 3) {
        c.addPath(path)
        c.setFillColor(color(fill))
        if let edge {
            c.setStrokeColor(color(edge))
            c.setLineWidth(width)
            c.drawPath(using: .fillStroke)
        } else {
            c.fillPath()
        }
    }

    func oval(_ x: Double, _ y: Double, _ rx: Double, _ ry: Double, _ fill: Int, _ edge: Int? = nil) {
        draw(
            CGPath(
                ellipseIn: CGRect(x: x - rx, y: y - ry, width: 2 * rx, height: 2 * ry), transform: nil),
            fill, edge)
    }

    func box(
        _ x: Double, _ y: Double, _ w: Double, _ h: Double, _ r: Double, _ fill: Int, _ edge: Int? = nil
    ) {
        draw(
            CGPath(
                roundedRect: CGRect(x: x, y: y, width: w, height: h),
                cornerWidth: r, cornerHeight: r, transform: nil), fill, edge)
    }

    func points(_ values: [Point]) -> CGMutablePath {
        let p = CGMutablePath()
        p.addLines(between: values.map { CGPoint(x: $0.0, y: $0.1) })
        return p
    }

    func line(_ pts: [Point], _ colorCode: Int, _ width: Double) {
        c.addPath(points(pts))
        c.setStrokeColor(color(colorCode))
        c.setLineWidth(width)
        c.strokePath()
    }

    func curve(_ start: Point, _ control: Point, _ end: Point, _ value: Int, _ width: Double) {
        c.move(to: CGPoint(x: start.0, y: start.1))
        c.addQuadCurve(to: CGPoint(x: end.0, y: end.1), control: CGPoint(x: control.0, y: control.1))
        c.setStrokeColor(color(value))
        c.setLineWidth(width)
        c.strokePath()
    }

    func wash(_ top: Int, _ bottom: Int, _ y: Double, _ end: Double) {
        let shades = [color(top), color(bottom)] as CFArray
        let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB),
            colors: shades, locations: nil)!
        c.drawLinearGradient(
            gradient, start: CGPoint(x: 0, y: y), end: CGPoint(x: 0, y: end),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    }

    func background(_ mountain: Mountain) {
        let route = mountain.route
        switch mountain {
        case .cat: wash(0x9ebeb2, 0xf7e6c6, 0, 590)
        case .pudding: wash(0xf6c6ad, 0xffe9cd, 0, 740)
        case .ice: wash(0x79badb, 0xf3ece0, 0, 600)
        }
        c.saveGState()
        c.setAlpha(0.22)
        oval(74, 38, 240, 230, 0xfff9df)
        oval(993, 136, 112, 112, 0xfff8d7)
        oval(280, 286, 47, 47, 0xfff8d7)
        for (x, y) in [(180.0, 200.0), (505.0, 114.0), (907.0, 310.0), (600.0, 210.0)] {
            draw(
                points([
                    (x, y - 15), (x + 4, y - 4), (x + 12, y), (x + 4, y + 4), (x, y + 15), (x - 4, y + 4),
                    (x - 12, y), (x - 4, y - 4),
                ]), 0xffffff)
        }
        c.restoreGState()
        let ridge = stride(from: 0.0, through: 1000.0, by: 2).map { ($0, route.height($0)) }
        switch mountain {
        case .cat:
            let whole = points(ridge + [(1000, 900), (0, 900)])
            c.saveGState()
            c.addPath(whole)
            c.clip()
            wash(0xf7ae5a, 0xdb783c, 370, 855)
            for (i, x) in [42.0, 129, 224, 462, 541, 618, 850, 919].enumerated() {
                let h = route.height(x)
                let d = i < 3 ? 55.0 : -18.0
                draw(
                    points([(x - 37, h - 40), (x + 33, h - 40), (x + d, h + 105), (x + d - 12, h + 118)]),
                    0xc96536)
            }
            draw(points([(323, 422), (383, 338), (445, 410), (371, 395)]), 0xf8bb95)
            draw(points([(663, 394), (755, 270), (806, 438), (742, 381)]), 0xffc09d)
            oval(553, 745, 281, 180, 0xffedcc)
            oval(535, 671, 117, 189, 0xffedcc)
            oval(733, 690, 110, 98, 0xffedcc)
            oval(368, 699, 106, 91, 0xffedcc)
            for side in [-1.0, 1.0] {
                let x = 542 + side * 153
                curve((x - 60, 562), (x, 616), (x + 61, 555), 0x613621, 12)
                oval(x, 620, 44, 13, 0xf19970)
                for i in 0...2 {
                    let y = 653.0 + Double(i) * 19
                    let base = 540 + 128 * side
                    curve(
                        (base, y), (base + 96 * side, y - 25), (base + 223 * side, y + Double(i - 1) * 35),
                        0xfff5e1, 5)
                }
                curve((536, 650), (533 + side * 37, 706), (538 + side * 77, 657), 0x8f5134, 6)
            }
            draw(points([(508, 626), (565, 626), (536, 653)]), 0xc26b5e, 0xc26b5e, 10)
            c.restoreGState()
            oval(480, 912, 780, 143, 0x7da8a3)
            oval(273, 795, 147, 74, 0xffecca)
            oval(709, 814, 162, 65, 0xffedcf)
            for x in [245.0, 295, 655, 710] {
                curve((x, 867), (x - 17, 848), (x, 816), 0xd8b697, 5)
            }
        case .pudding:
            oval(502, 771, 492, 105, 0xd49979)
            oval(491, 739, 480, 111, 0xf8eee7)
            oval(491, 731, 418, 85, 0xe4d0b9)
            oval(505, 724, 402, 72, 0xb94e1f)
            let body = points(ridge.filter { $0.0 >= 110 && $0.0 <= 874 })
            body.addQuadCurve(to: CGPoint(x: 110, y: 684), control: CGPoint(x: 502, y: 848))
            c.saveGState()
            c.addPath(body)
            c.clip()
            wash(0xffb843, 0xffe78a, 374, 710)
            line([(242, 666), (298, 455)], 0xffefac, 39)
            line([(827, 694), (731, 427)], 0xf6a238, 50)
            oval(503, 391, 275, 54, 0x863b20)
            oval(500, 380, 280, 56, 0xac4a1e)
            curve((284, 395), (470, 339), (673, 376), 0xe97c31, 11)
            line([(403, 432), (397, 492)], 0x913b1a, 31)
            line([(681, 413), (693, 459)], 0x913b1a, 27)
            c.restoreGState()
        case .ice:
            let base = points(ridge + [(1000, 840), (0, 840)])
            c.saveGState()
            c.addPath(base)
            c.clip()
            wash(0xf65372, 0xfffdff, 331, 653)
            for i in 0..<540 {
                let x = Double((i * 389) % 1000)
                let y = Double((i * i * 31 + 153 * i) % 461) + 241
                let r = Double(6 + i % 17)
                c.saveGState()
                c.setAlpha(0.13 + Double(i % 4) * 0.06)
                draw(
                    points([(x - r, y), (x + 4, y - r), (x + r, y), (x + 1, y + r)]),
                    i % 3 == 0 ? 0xf599ac : 0xffffff)
                c.restoreGState()
            }
            c.restoreGState()
            box(319, 839, 362, 41, 20, 0x35808d)
            let bowl = points([(0, 666), (1000, 666)])
            bowl.addCurve(
                to: CGPoint(x: 0, y: 666), control1: CGPoint(x: 807, y: 928),
                control2: CGPoint(x: 204, y: 930))
            draw(bowl, 0x408f9d)
            curve((20, 701), (483, 837), (982, 704), 0x8bced2, 19)
            box(0, 654, 1000, 42, 19, 0xf9f2df)
        }
    }
}
