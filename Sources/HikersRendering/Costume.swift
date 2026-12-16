import CoreGraphics
import Foundation
import HikersCore

enum Costume {
    private static let trim: [Ornament: CGImage] = [
        .sprout: Fixtures.stamp(
            """
            ....#####
            ...#aaat#
            ..#awat#
            ..#aat#
            ...#t#
            ...#t#
            ....##
            """),
        .leaves: Fixtures.stamp(
            """
            .###...###
            #aat#.#aaat#
            #watt#taat#
            .##at#at##
            ...##t##
            .....t#
            .....##
            """),
        .feather: Fixtures.stamp(
            """
            .####
            #wwwa#
            #waaaw#
            .#waww#
            ..##aw#
            ....#as#
            ......#s#
            .......##
            """),
        .ribbon: Fixtures.stamp(
            """
            .###....###.
            #rrr#..#rrr#
            #rwr####rwr#
            #rrr#yy#rrr#
            #rrm####mrr#
            .##rm##mr##.
            ..###..###..
            """),
        .goggles: Fixtures.stamp(
            """
            .####..####.
            #swws##swws#
            #saalsssaal#
            #sall##sall#
            .####..####.
            """),
    ]

    // Landmarks in the unscaled Cast atlas crops, ordered by pose.
    private struct Cut {
        let pom, band, bend, tip, hem, seam: CGPoint
        init(
            _ x: Double, _ y: Double, _ left: Double, _ top: Double, _ right: Double, _ bottom: Double,
            _ from: Double, _ base: Double, _ to: Double, _ end: Double
        ) {
            pom = CGPoint(x: x, y: y)
            band = CGPoint(x: left, y: top)
            tip = CGPoint(x: right, y: bottom)
            bend = CGPoint(x: (left + right) / 2, y: bottom - 10)
            hem = CGPoint(x: from, y: base)
            seam = CGPoint(x: to, y: end)
        }
    }
    private static let cuts = [
        Cut(83, 28, 44, 121, 166, 92, 77, 242, 148, 242),
        Cut(93, 30, 66, 113, 189, 86, 112, 220, 148, 216),
        Cut(86, 30, 59, 120, 174, 77, 94, 226, 129, 215),
        Cut(84, 32, 49, 129, 175, 94, 77, 240, 89, 233),
    ]

    static func dress(
        _ a: Actor, pose: Int, bounds: CGRect, image: CGImage, lift: Double, drift: Double, in c: CGContext
    ) {
        let look = a.personality, cut = cuts[pose]
        let t = (look.warmth + 1) / 2
        let color: CGColor
        switch a.kind {
        case .red: color = CGColor(red: 1, green: 0.71 - t * 0.25, blue: 0.75 - t * 0.64, alpha: 0.82)
        case .yellow: color = CGColor(red: 1, green: 0.96 - t * 0.36, blue: 0.76 - t * 0.7, alpha: 0.85)
        default: color = CGColor(red: 0.33 + t * 0.42, green: 0.94, blue: 0.8 - t * 0.56, alpha: 0.76)
        }
        c.saveGState()
        c.translateBy(x: bounds.minX, y: bounds.maxY)
        c.scaleBy(x: bounds.width / Double(image.width), y: -bounds.height / Double(image.height))
        c.setStrokeColor(color)
        c.setLineWidth(10)
        c.move(to: cut.hem); c.addLine(to: cut.seam); c.strokePath()
        c.translateBy(
            x: drift * Double(image.width) / bounds.width, y: -lift * Double(image.height) / bounds.height)
        c.setLineWidth(13)
        c.move(to: cut.band); c.addQuadCurve(to: cut.tip, control: cut.bend); c.strokePath()
        if look.stitched {
            c.setFillColor(CGColor(gray: 0.13, alpha: 1))
            c.fill(CGRect(x: cut.band.x + 11, y: cut.band.y - 23, width: 32, height: 23))
            c.setFillColor(CGColor(gray: 1, alpha: 1))
            for dx in [15.0, 31] {
                c.fill(CGRect(x: cut.band.x + dx, y: cut.band.y - 20, width: 8, height: 17))
            }
        }
        if let decoration = trim[look.ornament] {
            let center = look.ornament == .goggles ? cut.bend.offset(0, -17) : cut.pom
            let width = look.ornament == .goggles ? 107.0 : 91
            let height = width * Double(decoration.height) / Double(decoration.width)
            c.translateBy(x: center.x, y: center.y)
            c.scaleBy(x: 1, y: -1)
            c.draw(decoration, in: CGRect(x: -width / 2, y: -height / 2, width: width, height: height))
        }
        c.restoreGState()
    }
}
