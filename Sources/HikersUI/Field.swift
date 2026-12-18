import SwiftUI
import HikersCore

struct Field {
    let rect: CGRect
    let size: CGSize
    let bin: CGRect
    let visible: CGRect
    func panelWidth(trailing: CGFloat, largeText: Bool) -> CGFloat? {
        let free = visible.maxX - rect.maxX - trailing
        return !largeText && free >= 260 ? min(540, free) : nil
    }

    var screen: CGRect {
        CGRect(
            origin: point(visible.origin),
            size: CGSize(width: visible.width / scale, height: visible.height / scale))
    }
    var viewport: CGRect {
        let clip = rect.intersection(visible)
        if clip.isNull { return CGRect(origin: .zero, size: size) }
        return CGRect(
            origin: point(clip.origin), size: CGSize(width: clip.width / scale, height: clip.height / scale))
    }
    let camera: Camera
    var scale: Double { rect.width / size.width }
    func point(_ p: CGPoint) -> CGPoint { Camera.map(p, in: rect, to: size) }

    static func photo(in area: CGSize, size: CGSize, camera: Camera, bin: CGRect) -> Field {
        Field(
            rect: camera.rect(size, in: area), size: size, bin: bin,
            visible: CGRect(origin: .zero, size: area), camera: camera)
    }

    static func opening(in area: CGSize, insets: EdgeInsets) -> Field {
        let top = max(10, insets.top) + 44
        let height = max(1, area.height - top - insets.bottom)
        let width = max(1, area.width - insets.leading - insets.trailing)
        let side = min(560, height, width)
        let rect = CGRect(
            x: insets.leading + (width - side) / 2, y: top + (height - side) / 2,
            width: side, height: side)
        return Field(
            rect: rect, size: CGSize(width: Terrain.baseSide, height: Terrain.baseSide),
            bin: .null, visible: rect, camera: Camera())
    }

    var printRect: CGRect {
        Simulation.printBounds.applying(CGAffineTransform(scaleX: scale, y: scale))
            .offsetBy(dx: rect.minX, dy: rect.minY)
    }

    var photoRect: CGRect {
        let border = printRect.width * 0.038
        var inner = printRect.insetBy(dx: border, dy: border)
        inner.size.height -= border * 1.6
        return inner
    }
}
