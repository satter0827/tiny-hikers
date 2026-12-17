import CoreGraphics
import Foundation
import HikersCore

extension Motif {
    var grounded: Bool {
        switch self {
        case .flake, .thaw, .whiteEye, .butterfly, .petals, .swallow, .drops, .rainbow, .chime,
            .summerCloud, .fireworks, .goldfish, .dragonfly, .highCloud, .falling, .wind, .crystal:
            false
        default: true
        }
    }
}

/// Only the sky uses free space. The picture and controls always keep their existing size.
struct SkyLayout: Equatable {
    let area: CGRect
    let opening: Bool
    let ornament: CGRect?
    let sunRoom: CGRect

    init(size: CGSize, safe: CGRect, photo: CGRect, opening: Bool, grounded: Bool = false) {
        area = CGRect(origin: .zero, size: size)
        self.opening = opening
        let available = safe.intersection(area)
        guard !available.isEmpty else { sunRoom = .zero; ornament = nil; return }
        let above = CGRect(
            x: available.minX, y: available.minY, width: available.width,
            height: max(0, min(available.maxY, photo.minY) - available.minY))
        let below = CGRect(
            x: available.minX, y: max(available.minY, photo.maxY), width: available.width,
            height: max(0, available.maxY - max(available.minY, photo.maxY)))
        let left = CGRect(
            x: available.minX, y: available.minY,
            width: max(0, min(available.maxX, photo.minX) - available.minX),
            height: available.height)
        let right = CGRect(
            x: max(available.minX, photo.maxX), y: available.minY,
            width: max(0, available.maxX - max(available.minX, photo.maxX)),
            height: available.height)
        // The space immediately above an empty print is the hikers' walking surface.
        let gaps = opening ? [below, left, right] : [below, above, left, right]
        let gap = gaps.max { min($0.width, $0.height) < min($1.width, $1.height) }!
        let short = min(size.width, size.height)
        let room = opening && below.height > short * 0.22 ? below : gap
        let headroom = above.height - photo.width * 0.30
        sunRoom =
            headroom > 60
            ? CGRect(x: above.minX, y: above.minY, width: above.width, height: headroom)
            : (room == left ? right : left)
        let extent = min(short * (opening ? 0.17 : 0.11), min(room.width, room.height) - 20)
        if extent >= 30 {
            let margin = extent / 2 + 10
            let x =
                room.width > room.height ? min(room.maxX - margin, room.minX + room.width * 0.74) : room.midX
            let y =
                opening && grounded ? min(room.maxY - margin, area.height * 0.92 - extent * 0.4) : room.midY
            ornament = CGRect(
                x: x - extent / 2, y: max(room.minY + margin, y) - extent / 2, width: extent, height: extent)
        } else {
            ornament = nil
        }
    }
}

private struct Tint {
    let r, g, b: Double
    init(_ rgb: Int) {
        self.init(Double(rgb >> 16) / 255, Double(rgb >> 8 & 255) / 255, Double(rgb & 255) / 255)
    }
    init(_ r: Double, _ g: Double, _ b: Double) { self.r = r; self.g = g; self.b = b }
    func blend(_ other: Self, _ t: Double) -> Self {
        let f = max(0, min(1, t))
        return Self(r + (other.r - r) * f, g + (other.g - g) * f, b + (other.b - b) * f)
    }
    func color(_ alpha: Double = 1) -> CGColor {
        CGColor(red: r, green: g, blue: b, alpha: alpha)
    }
}

private struct Palette {
    let top, low, hill: Tint
    let night: Double
    private static let seasons = [
        (0x589ad1, 0xffeee0, 0x7091bc), (0x379cdd, 0xfff3dc, 0x69ad98),
        (0x197acb, 0xbff9ed, 0x288f83), (0x548dcb, 0xffdb9e, 0xcd814a),
    ]
    init(_ sky: Sky) {
        let sun = sky.sun, month = sky.almanac.month
        let season = month / 3 % 4
        let a = Self.seasons[season], b = Self.seasons[(season + 1) % 4]
        let f = month % 3 == 2 ? sky.almanac.transition : 0
        let night = max(0, min(1, (Sun.horizon - sun.altitude) / (Sun.horizon - Sun.twilight)))
        self.night = night
        let light = (sun.altitude - Sun.horizon) / 15
        func shade(dawn: Int, dusk: Int, day: Int, next: Int, dark: Int) -> Tint {
            Tint(dawn).blend(Tint(dusk), sun.westward)
                .blend(Tint(day).blend(Tint(next), f), light).blend(Tint(dark), night)
        }
        top = shade(dawn: 0x786dac, dusk: 0x554d9c, day: a.0, next: b.0, dark: 0x08142f)
        low = shade(dawn: 0xffad99, dusk: 0xff8457, day: a.1, next: b.1, dark: 0x213d6a)
        hill = shade(dawn: 0xbd7da0, dusk: 0x8b506a, day: a.2, next: b.2, dark: 0x091a37)
    }
}

struct Landscape: Equatable {
    static func time(at tick: Int) -> Double {
        let framesPerSecond = 12
        let stride = max(1, Simulation.frequency / framesPerSecond)
        return Double(tick / stride * stride) / Double(Simulation.frequency)
    }

    struct Touch: Equatable {
        let point: CGPoint
        let age: Double
    }
    let sky: Sky
    let layout: SkyLayout
    let time: Double
    let touch: Touch?
    let quiet: Bool

    func draw(in c: CGContext) {
        let area = layout.area, day = sky.almanac
        guard !area.isEmpty else { return }
        let shades = Palette(sky)
        let base = Tint(0x0c1730)
        let strength = layout.opening ? 1.0 : 0.34
        let top = base.blend(shades.top, strength), low = base.blend(shades.low, strength)
        let gradient = CGGradient(
            colorsSpace: CGColorSpace(name: CGColorSpace.sRGB)!,
            colors: [top.color(), low.color(), low.blend(shades.hill, 0.36).color()] as CFArray,
            locations: [0, 0.78, 1])!
        c.saveGState()
        defer { c.restoreGState() }
        c.clip(to: area)
        c.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: area.height), options: [])
        c.setShouldAntialias(false)
        let t = quiet ? 0 : time
        if layout.opening {
            let unit = max(1, (min(area.width, area.height) / 166).rounded())
            atmosphere(c, shades, unit: unit, t: t)
            drift(c, unit: unit, t: t)
            hills(c, shades, unit: unit)
        }
        guard let mark = layout.ornament else { return }
        let nearby = touch.flatMap { mark.insetBy(dx: -24, dy: -24).contains($0.point) ? $0.age : nil }
        let bounce = nearby.map { sin(.pi * $0) * 6 } ?? 0
        let sway = day.motif.grounded ? 0 : sin(t * 1.7) * 2
        let y = quiet || !layout.opening ? mark.midY : mark.midY + sway - bounce
        let center = CGPoint(x: mark.midX, y: y)
        let transition = day.festival == nil ? day.transition : 0
        let alpha = layout.opening ? 1.0 : 0.64
        if transition > 0 && mark.width >= 50 {
            // Leave a separate patch for next month's first sign, keeping both silhouettes legible.
            let preview = mark.width * (0.30 + 0.2 * transition)
            let main = mark.width - preview
            c.stamp(day.motif, at: CGPoint(x: center.x - preview / 2, y: y), size: main, alpha: alpha)
            c.stamp(
                day.next, at: CGPoint(x: center.x + main / 2, y: y), size: preview, alpha: alpha * transition)
        } else {
            c.stamp(day.motif, at: center, size: mark.width, alpha: alpha)
        }
        if layout.opening && !quiet {
            if let nearby {
                sparkle(c, center: center, radius: mark.width * (0.52 + nearby * 0.38), alpha: 1 - nearby)
            }
            if day.motif == .fireworks && shades.night > 0 {
                let fraction = (t / 2).truncatingRemainder(dividingBy: 1)
                sparkle(
                    c, center: center, radius: mark.width * (0.36 + fraction),
                    alpha: (1 - fraction) * shades.night)
            }
        }
    }

    private func drift(_ c: CGContext, unit: Double, t: Double) {
        let tint: Tint
        switch sky.almanac.weekly {
        case .cherry, .sakura, .petals, .plum, .blossom: tint = Tint(0xffb3cc)
        case .crimson, .maple, .leaf, .falling, .ginkgo: tint = Tint(0xff9840)
        case .flake, .snow, .snowman, .crystal: tint = Tint(0xfffaff)
        default: return
        }
        let frame = layout.area
        let seed = sky.almanac.seed
        for i in 0..<12 {
            let phase = Double((seed * 11 + i * 37) % 101) + t
            let x = Double((seed * 17 + i * 53) % 101) / 101 * frame.width + sin(phase * 0.5) * 13
            let y = (phase * Double(9 + i % 5)).truncatingRemainder(dividingBy: frame.height)
            c.setFillColor(tint.color(0.76))
            c.fill(CGRect(x: x.rounded(), y: y.rounded(), width: unit * 2, height: unit))
            c.fill(
                CGRect(
                    x: x.rounded() + cos(phase).rounded() * unit, y: y.rounded() + unit, width: unit,
                    height: unit))
        }
    }

    private func sparkle(_ c: CGContext, center: CGPoint, radius: Double, alpha: Double) {
        for i in 0..<10 {
            let angle = Double(i) * Double.pi / 5
            c.setFillColor(Tint(i % 2 == 0 ? 0xffde62 : 0xffadc1).color(alpha))
            c.fill(
                CGRect(
                    x: center.x + cos(angle) * radius, y: center.y + sin(angle) * radius, width: 4, height: 4)
            )
        }
    }

    private func atmosphere(_ c: CGContext, _ shades: Palette, unit: Double, t: Double) {
        let w = layout.area.width, h = layout.area.height
        let sun = sky.sun
        let seed = sky.almanac.seed
        let night = shades.night
        if night > 0 {
            let milky = sky.almanac.motif == .bamboo
            for i in 0..<(milky ? 100 : 32) {
                let x = Double((seed + i * 107) % 997) / 997
                let band = milky && i >= 32
                let y =
                    band
                    ? 0.1 + x * 0.6 + Double((i * 13) % 17) * 0.005
                    : Double((seed * 3 + i * i * 31) % 881) / 997
                let size = i % 5 == 0 ? 2 * unit : unit
                c.setFillColor(
                    Tint(i % 5 == 0 ? 0xffdc74 : 0xe7f8ff).color(
                        night * (0.68 + 0.22 * sin(t * 1.3 + Double(i)))))
                let point = CGRect(x: (x * w).rounded(), y: (y * h).rounded(), width: size, height: size)
                if i % 5 == 0 {
                    c.fill(point.insetBy(dx: -unit, dy: unit / 2))
                    c.fill(point.insetBy(dx: unit / 2, dy: -unit))
                } else {
                    c.fill(point)
                }
            }
        }
        let room = layout.sunRoom
        func disk(moon: Bool, opacity: Double) {
            guard opacity > 0, min(room.height, room.width) > 54 else { return }
            let x = room.minX + room.width * (moon ? 0.73 : 0.18 + sun.westward * 0.64)
            let y = room.minY + room.height * (moon ? 0.34 : 0.54 - 0.29 * min(1, max(0, sun.altitude / 50)))
            let radius = min(10 * unit, room.height * 0.17, room.width * 0.15)
            for (size, alpha) in [(1.45, 0.13), (1.2, 0.21), (1.0, 0.96)] {
                c.setFillColor(Tint(moon ? 0xfff1b8 : 0xffed94).color(alpha * opacity))
                let rows = Int(ceil(radius * size / unit))
                for i in -rows...rows {
                    let dx = (Double(rows * rows - i * i).squareRoot().rounded() + 0.5) * unit
                    c.fill(CGRect(x: x - dx, y: y + Double(i) * unit, width: dx * 2, height: unit))
                }
            }
        }
        disk(moon: false, opacity: 1 - night)
        if sky.almanac.motif == .dumplings { disk(moon: true, opacity: night) }
        for i in 0..<4 {
            let speed = Double(2 + i)
            let at = (Double((seed + i * 83) % 251) / 251 * (w + 120) + t * speed).truncatingRemainder(
                dividingBy: w + 120)
            let x = (at - 80).rounded(), y = (h * [0.19, 0.34, 0.57, 0.78][i]).rounded()
            c.setFillColor(Tint(0xfff7dc).color((1 - night) * 0.36))
            let scale = unit * Double(1 + (seed + i) % 2)
            for (row, count) in [5, 9, 15, 20, 25].enumerated() {
                let offset = Double([8, 6, 3, 2, 0][row]) * scale
                c.fill(
                    CGRect(
                        x: x + offset, y: y + Double(row) * scale, width: Double(count) * scale, height: scale
                    ))
            }
        }
    }

    private func hills(_ c: CGContext, _ shades: Palette, unit: Double) {
        let w = layout.area.width, h = layout.area.height
        let step = unit * 2
        for layer in 0...1 {
            let near = layer == 1
            c.setFillColor(shades.low.blend(shades.hill, near ? 0.90 : 0.58).color())
            for x in stride(from: 0.0, to: w, by: step) {
                let u = x / w
                let ridge = abs(u - (near ? 0.48 : 0.62))
                let level = (near ? 0.98 : 0.93) - ridge * 0.14 + sin(u * 15 + Double(layer) * 4) * 0.021
                var y = (h * level / unit).rounded() * unit
                if near, sky.almanac.motif.grounded, let spot = layout.ornament {
                    let d = max(0, abs(x - spot.midX) - spot.width * 0.48)
                    let crest = spot.midY + spot.height * 0.38
                    y = (min(y, crest + d * 0.45) / unit).rounded() * unit
                }
                c.fill(CGRect(x: x, y: y, width: step, height: h - y))
                if near && (Int(x / step) * 13) % 23 < 4 {
                    for j in 0..<4 {
                        c.fill(
                            CGRect(
                                x: x - Double(j) * unit, y: y - Double(4 - j) * step,
                                width: Double(2 * j + 1) * unit, height: step))
                    }
                }
            }
        }
    }
}
