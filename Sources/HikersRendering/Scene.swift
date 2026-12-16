import CoreGraphics
import Foundation
import HikersCore

public struct ExpeditionRenderer: Sendable {
    public let plan: Expedition
    public let background: CGImage
    public init(photo: CGImage, plan: Expedition) {
        background = photo
        self.plan = plan
    }

    // Initialize the translucent illustration layers once, before parallel frame sampling.
    private static let illustrations = Dictionary(
        uniqueKeysWithValues: Mountain.allCases.map { mountain in
            let context = context(width: 2000, height: 1800)!
            context.scaleBy(x: 2, y: 2)
            context.setLineCap(.round)
            context.setLineJoin(.round)
            Ink(c: context).background(mountain)
            return (mountain, context.makeImage()!)
        })

    public init(_ mountain: Mountain) {
        self.init(photo: Self.illustrations[mountain]!, plan: Expedition(mountain))
    }

    /// The caller supplies top-left coordinates, with the photo's aspect ratio.
    public func draw(frame: Int, in c: CGContext, size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        c.saveGState()
        defer { c.restoreGState() }
        let canvas = plan.trail.canvas
        c.scaleBy(x: size.width / canvas.width, y: size.height / canvas.height)
        let rect = CGRect(origin: .zero, size: canvas)
        c.clip(to: rect)
        c.saveGState()
        c.translateBy(x: 0, y: canvas.height)
        c.scaleBy(x: 1, y: -1)
        c.draw(background, in: rect)
        c.restoreGState()
        c.setLineCap(.round)
        c.setLineJoin(.round)
        let ink = Ink(c: c)
        let poses = plan.poses(frame: frame)
        let helper = poses[Climber.helper.rawValue]
        let rookie = poses[Climber.rookie.rawValue]
        let grip = CGPoint(x: (helper.x + rookie.x) / 2, y: (helper.y + rookie.y) / 2 - 44 * helper.scale)
        let separation = abs(helper.distance - rookie.distance) / helper.scale
        let contact = max(0, min(1, (84 - separation) / 20)) * min(helper.reach, rookie.reach)
        for pose in poses {
            ink.hiker(pose, on: plan.trail, grip: grip, contact: pose.person == .leader ? 0 : contact)
        }
        if (Playback.photo..<Playback.photo + 5).contains(frame) {
            c.setFillColor(ink.color(0xfff7df, 0.63 * Double(Playback.photo + 5 - frame) / 5))
            c.fill(rect)
        }
    }

    private static func context(width: Int, height: Int) -> CGContext? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8,
                bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        return context
    }

    public func bitmap(frame: Int, width: Int = 1000, height: Int? = nil) -> CGImage? {
        guard (2...4096).contains(width) else { return nil }
        let h =
            height.map { Double($0) }
            ?? (Double(width) / plan.trail.canvas.width * plan.trail.canvas.height).rounded()
        guard (2...4096).contains(h), let context = Self.context(width: width, height: Int(h)) else {
            return nil
        }
        draw(frame: frame, in: context, size: CGSize(width: Double(width), height: h))
        return context.makeImage()
    }
}

extension Ink {
    func hiker(_ pose: Pose, on trail: Trail, grip: CGPoint, contact: Double) {
        let red = pose.person == .leader
        let coat = red ? 0xeb4932 : (pose.person == .helper ? 0xffb72d : 0x269d82)
        let shade = red ? 0xab3024 : (pose.person == .helper ? 0xe78322 : 0x166651)
        let face = pose.gaze
        let turn = face < 0 ? -1.0 : 1.0
        let target = grip.applying(c.ctm)
        c.saveGState()
        defer { c.restoreGState() }
        c.translateBy(x: pose.x, y: pose.y)
        let facing = cos(pose.angle) < 0 ? -1.0 : 1.0
        c.scaleBy(x: facing * pose.scale, y: pose.scale)
        let incline = atan2(sin(pose.angle), abs(cos(pose.angle)))
        let seat = 15 * pose.sit
        let hip = -25.0 - pose.lift + seat
        for side in [-1.0, 1.0] {
            let foot = trail.foothold(for: pose, side: side)
            let x = facing * (foot.x - pose.x) / pose.scale
            let ground = (foot.y - pose.y) / pose.scale
            let raised = max(0, side * pose.stride) * 11
            let ankle = ground - raised - 5
            c.saveGState()
            c.setAlpha(0.26)
            c.translateBy(x: x, y: ground)
            c.rotate(by: incline)
            oval(0, 1, 12, 3, dark)
            c.restoreGState()
            let knee = (x * 0.64 + turn * (5 + pose.sit * 7), (hip + ankle) / 2 - raised / 2 - seat / 2)
            line([(side * 6, hip), knee, (x, ankle)], dark, 10)
            line([(side * 6, hip), knee, (x, ankle)], 0x465560, 5)
            c.saveGState()
            c.translateBy(x: x, y: ground - raised)
            c.rotate(by: incline)
            c.translateBy(x: 0, y: -5)
            box(-8, -5, 18, 10, 4, 0x79432e, dark)
            c.restoreGState()
        }

        c.translateBy(x: 0, y: hip)
        c.rotate(by: pose.lean)
        c.scaleBy(x: turn, y: 1)
        box(-26, -29, 19, 30, 6, 0x7e5440, dark)
        line([(-24, -18), (-13, -18)], 0xf6d9a3, 3)
        box(-16, -34, 33, 36, 11, coat, dark)
        box(-14, -6, 29, 6, 3, shade)
        line([(5, -26), (5, -5)], dark, 2)
        for side in [-1.0, 1.0] {
            let front = side == 1
            let signal = front ? pose.wave : 0
            let reach = front ? pose.reach : 0
            let pole = front ? pose.flag : 0
            var handX = 19 * side + side * pose.stride * 9 + 12 * signal + 16 * reach + 8 * pole
            var handY =
                -7 - abs(pose.stride) * 8 - 39 * signal - 13 * pole - (turn > 0 ? 35 : -10) * reach
            if front && contact > 0 {
                let local = target.applying(c.ctm.inverted())
                handX += (local.x - handX) * contact
                handY += (local.y - handY) * contact
            }
            let arm: [Point] = [(side * 12, -22), (side * 20, -15 - 12 * signal), (handX, handY)]
            line(arm, dark, 12)
            line(arm, coat, 7)
            if pole > 0 {
                c.saveGState()
                c.translateBy(x: handX, y: handY)
                c.rotate(by: 0.9 * (1 - pole))
                line([(0, 12), (0, -66 * pole)], dark, 4)
                if pole > 0.38 {
                    let y = -64 * pole
                    draw(points([(0, y), (30, y + 10), (0, y + 19)]), 0xff422a, dark, 2.5)
                }
                c.restoreGState()
            }
            oval(handX, handY, 6, 6, 0x5f4436, dark)
        }
        box(-17, -37, 36, 10, 5, 0xffefd4, dark)
        let head = abs(face) * 4
        c.translateBy(x: head, y: -51)
        c.rotate(by: pose.lean * 0.7)
        oval(0, 0, 21, 20, 0xffd6ab, dark)
        oval(-17, 3, 5, 7, 0xefab81)
        oval(-11, 7, 4, 2.6, 0xef997c)
        oval(14, 7, 4, 2.6, 0xef997c)
        for dx in [-7.0, 7.0] {
            let eye = dx + abs(face) * 6
            if pose.wave > 0.85 || pose.lunch > 0.8 {
                curve((eye - 3, 2), (eye, -3), (eye + 3, 2), dark, 2.7)
            } else {
                oval(eye, 1, 2.8, 3.6, dark)
            }
        }
        curve((head - 3, 8), (head, 11), (head + 4, 8), dark, 2)
        oval(-2, -19, 22, 14, coat, dark)
        box(-25, -16, 48, 9, 5, shade, dark)
        line([(-19, -13), (16, -13)], coat, 3)
        oval(-9, -35, 7, 7, 0xfff2cd, dark)
        if pose.lunch > 0 {
            c.translateBy(x: 22, y: 43)
            c.scaleBy(x: pose.lunch, y: pose.lunch)
            let rice = points([(-20, 4), (0, -26), (22, 4)])
            draw(rice, 0xfffae4, dark, 11)
            draw(rice, 0xfffae4, 0xfffae4, 6)
            box(-7, -5, 14, 14, 2, 0x344939)
        }
    }
}
