import CoreGraphics
import Foundation
import HikersCore

public struct SceneRenderer: Sendable {
    public let background: CGImage
    public let size: CGSize
    public init(_ image: CGImage) {
        background = image
        size = Terrain.size(aspect: Double(image.width) / Double(image.height))
    }

    public func bitmap(frame: Frame, width: Int, height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
            let c = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        c.translateBy(x: 0, y: Double(height)); c.scaleBy(x: 1, y: -1)
        draw(frame: frame, in: c, size: CGSize(width: width, height: height))
        return c.makeImage()
    }

    public func draw(frame: Frame, in c: CGContext, size output: CGSize) {
        c.saveGState()
        c.scaleBy(x: output.width / size.width, y: output.height / size.height)
        c.saveGState()
        c.translateBy(x: 0, y: size.height); c.scaleBy(x: 1, y: -1)
        c.draw(background, in: CGRect(origin: .zero, size: size))
        c.restoreGState()
        Self.sprites(frame, in: c)
        c.restoreGState()
    }

    public static func sprites(_ frame: Frame, in c: CGContext, reduceMotion: Bool = false) {
        c.saveGState()
        c.interpolationQuality = .none
        c.setShouldAntialias(false)
        // The bridge deck follows the very same curve as a walker's boots.
        for a in frame.actors where a.span != nil {
            if a.action == .dangling {
                draw(a, tick: frame.tick, in: c, quiet: reduceMotion)
            } else if let span = a.span {
                bridge(span, in: c)
            }
        }
        for a in frame.actors where !a.kind.person && a.kind != .bridge && a.carriedBy == nil {
            draw(a, tick: frame.tick, in: c, quiet: reduceMotion)
        }
        for a in frame.actors where a.kind.person { draw(a, tick: frame.tick, in: c, quiet: reduceMotion) }
        for a in frame.actors where a.carriedBy != nil {
            draw(a, tick: frame.tick, in: c, quiet: reduceMotion)
        }
        c.restoreGState()
    }

    private static func draw(_ a: Actor, tick: Int, in c: CGContext, quiet: Bool) {
        let phase = Double(tick + a.id * 31) / Double(Simulation.frequency)
        var pose = 0, h = a.kind.height
        var angle = quiet ? 0 : a.angle
        var lift = 0.0
        switch a.action {
        case .walk:
            let stride = phase * a.pace / 21
            let beat = Int(stride * 4) % 4
            pose = beat == 0 || beat == 2 ? 0 : 1
            if !quiet {
                h -= abs(sin(stride * .pi * 2)) * 2.5
                angle = (beat == 1 ? 0.07 : -0.03) * a.facing
            }
        case .air, .dangling: pose = 2
        case .sleep, .snack: pose = 3; h *= 0.78
        case .wave:
            pose = Int(phase * 5) % 2 == 0 ? 2 : 0
            if !quiet { lift = abs(sin(phase * 9)) * 7 }
        case .idle:
            if a.kind.person && !quiet { h += sin(phase * 4) * 1.4 }
        }
        if a.kind == .spring && a.effect > 0 && !quiet { h -= sin(a.effect * 26) * 6 }
        if a.kind.person && a.id > 6 { h *= 0.91 + Double(a.id % 4) * 0.045 }
        let image = Artwork.image(a.kind, pose: pose)
        let w = h * Double(image.width) / Double(image.height)
        c.saveGState()
        c.translateBy(x: a.position.x, y: a.position.y + (a.floor != nil ? 1.5 : 0))
        if a.floor != nil {
            c.setFillColor(CGColor(gray: 0.04, alpha: 0.34))
            c.fillEllipse(in: CGRect(x: -w * 0.35, y: -2, width: w * 0.7, height: 5))
        } else if a.action == .air && !quiet && abs(a.velocity.y) > 185 {
            let sign: Double = a.velocity.y > 0 ? -1 : 1
            c.setStrokeColor(CGColor(gray: 1, alpha: 0.86))
            c.setLineWidth(2.5)
            for x in [-5.0, 6.0] {
                let tail = CGPoint(x: x, y: -h / 2 + sign * (h / 2 + 3))
                c.move(to: tail)
                c.addLine(to: tail.offset(-a.velocity.x * 0.04, sign * (x < 0 ? 12 : 19)))
                c.strokePath()
            }
        }
        c.translateBy(x: 0, y: -lift - h / 2)
        c.rotate(by: angle)
        c.scaleBy(x: a.kind.person ? a.facing : 1, y: -1)
        c.draw(image, in: CGRect(x: -w / 2, y: -h / 2, width: w, height: h))
        if !quiet && a.kind.person {
            if a.action == .sleep {
                let offset = phase.truncatingRemainder(dividingBy: 1.4) * 14
                c.setFillColor(CGColor(gray: 1, alpha: 0.95))
                for j in 0...2 {
                    let x = w * 0.34 + Double(j) * 6, y = h / 2 + offset + Double(j) * 7
                    c.fill(CGRect(x: x, y: y, width: 5, height: 5))
                }
            } else if a.effect > 0 {
                c.setStrokeColor(CGColor(red: 1, green: 0.79, blue: 0.08, alpha: 1))
                c.setLineWidth(3.5)
                for j in -1...1 {
                    let x = Double(j) * 9
                    c.move(to: CGPoint(x: x, y: h / 2 + 4))
                    c.addLine(to: CGPoint(x: x * 1.6, y: h / 2 + 13))
                    c.strokePath()
                }
            }
        }
        c.restoreGState()
    }

    private static func bridge(_ path: Ridge, in c: CGContext) {
        let wood = CGColor(red: 0.94, green: 0.58, blue: 0.23, alpha: 1)
        let ink = CGColor(red: 0.11, green: 0.06, blue: 0.09, alpha: 1)
        let count = max(3, Int(path.width / 11))
        for offset in [0.0, -19.0] {
            for width in [5.0, 2.0] {
                c.setStrokeColor(width > 3 ? ink : wood); c.setLineWidth(width)
                c.addLines(between: path.points.map { $0.offset(0, offset) })
                c.strokePath()
            }
        }
        for i in 0...count {
            let p = path.at(path.left + path.width * Double(i) / Double(count))
            let post = i == 0 || i == count
            c.setFillColor(ink)
            c.fill(CGRect(x: p.x - 1.5, y: p.y - 20, width: 3, height: 21))
            let board = CGRect(x: p.x - 5, y: p.y - (post ? 28 : 0), width: 10, height: post ? 37 : 8)
            c.fill(board.insetBy(dx: -1.5, dy: -1.5))
            c.setFillColor(CGColor(red: 0.55, green: 0.23, blue: 0.08, alpha: 1))
            c.fill(board)
            c.setFillColor(wood)
            c.fill(CGRect(x: board.minX, y: board.minY, width: board.width - 2, height: board.height - 3))
            c.setFillColor(CGColor(red: 1, green: 0.82, blue: 0.46, alpha: 1))
            c.fill(CGRect(x: board.minX, y: board.minY, width: board.width - 2, height: 2))
            if post {
                for y in [-22.0, -18.0] {
                    c.setFillColor(ink)
                    c.fill(CGRect(x: p.x - 7, y: p.y + y, width: 14, height: 5))
                    c.setFillColor(wood)
                    c.fill(CGRect(x: p.x - 6, y: p.y + y + 1, width: 12, height: 2))
                }
            }
        }
    }
}
