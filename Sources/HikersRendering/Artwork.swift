import CoreGraphics
import Foundation
import HikersCore
import ImageIO

public enum Artwork {
    public static func background(_ sample: Backdrop) -> CGImage {
        load(sample.rawValue)
    }

    static func load(_ name: String) -> CGImage {
        let url = Bundle.module.url(forResource: name, withExtension: "png")!
        let source = CGImageSourceCreateWithURL(url as CFURL, nil)!
        return CGImageSourceCreateImageAtIndex(
            source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)!
    }

    // Opaque artwork bounds. Preserve the transparent margins of the master atlases.
    static let people: [CGImage] = {
        let atlas = load("Cast")
        return (0..<12).map { n in
            let col = n % 4, row = n / 4
            let x = [90, 416, 768, 1137][col], w = [191, 254, 270, 242][col]
            let top = [24, 37, 23, 62][col] + row * 362
            let bottom = [348, 352, 344, 355][col] + row * 362
            return atlas.cropping(to: CGRect(x: x, y: top, width: w, height: bottom - top))!
        }
    }()
    public static let icons: [CGImage] = {
        let atlas = load("Gear")
        let bounds: [(Int, Int, Int, Int)] = [
            (78, 118, 245, 215), (428, 83, 240, 267), (770, 102, 264, 240), (1124, 119, 264, 208),
            (65, 445, 249, 222), (385, 449, 322, 214), (782, 438, 236, 231), (1108, 456, 298, 199),
            (29, 807, 302, 198), (465, 755, 197, 270), (783, 755, 230, 270), (1111, 784, 287, 243),
        ]
        return bounds.map { atlas.cropping(to: CGRect(x: $0.0, y: $0.1, width: $0.2, height: $0.3))! }
    }()

    public static func image(_ kind: Kind, pose: Int = 0) -> CGImage {
        switch kind {
        case .red: people[pose]
        case .yellow: people[4 + pose]
        case .green: people[8 + pose]
        case .rice: icons[4]
        case .tent: icons[5]
        case .ball: icons[6]
        case .spring: icons[7]
        case .bridge: icons[8]
        case .flag: icons[9]
        case .seesaw: Fixtures.board
        case .rope: Fixtures.coil
        case .balloon: Fixtures.balloon
        }
    }
}
