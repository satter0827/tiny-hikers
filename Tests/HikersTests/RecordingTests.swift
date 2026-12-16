import CoreGraphics
@testable import HikersCore
import HikersRendering
import Testing

func recording(_ sample: Backdrop, count: Int) -> [Frame] {
    var game = Simulation(sample: sample, seed: 12)
    var tape = Recording()
    for _ in 0..<count * 2 { game.step(); tape.record(game) }
    return tape.capture(game)
}

@Test func historyIsBoundedAndNeverResimulates() throws {
    var game = Simulation(sample: .cat)
    var tape = Recording()
    #expect(tape.capture(game).count == 1)
    for _ in 0..<520 { game.step(); tape.record(game) }
    let before = tape.capture(game)
    #expect(before.count == 240)
    #expect(before.first?.tick == 42)
    #expect(before.last?.tick == 520)
    for a in game.actors { _ = game.remove(a.id) }
    #expect(tape.capture(game).last?.actors.isEmpty == true)
    #expect(!before.last!.actors.isEmpty)
    #expect(tape.capture(game)[0] == before[0])
}

@Test func spritesAndRenderingAreAvailable() throws {
    #expect(Artwork.icons.count == 12)
    for kind in Kind.allCases {
        #expect(Artwork.image(kind).height > 100)
        #expect(!kind.name.isEmpty)
    }
    for sample in Backdrop.allCases {
        #expect(!sample.title.isEmpty)
        let scene = SceneRenderer(Artwork.background(sample))
        for frame in recording(sample, count: 180).enumerated().filter({ $0.offset % 15 == 0 }).map(\.element)
        {
            let image = scene.bitmap(frame: frame, width: 196, height: 424)
            #expect(image?.height == 424)
        }
    }
}

@Test func tapBetweenTicksReachesTheSoundtrackExactlyOnce() throws {
    var game = Simulation(sample: .flan, seed: 9)
    var recording = Recording()
    game.tap(game.actors[0].id)
    for _ in 0..<4 { game.step(); recording.record(game) }
    let clip = recording.capture(game)
    #expect(clip.map(\.impact) == [true, false])
}

@Test func wavingKeepsBootsOnTheGround() throws {
    let ridge = try #require(Ridge([CGPoint(x: 30, y: 140), CGPoint(x: 370, y: 140)]))
    var game = Simulation(paths: [ridge], aspect: 1)
    game.add(.red, at: ridge.at(90))
    game.actors[0].action = .wave
    let context = try #require(
        CGContext(
            data: nil, width: 180, height: 160, bitsPerComponent: 8, bytesPerRow: 720,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue))
    context.translateBy(x: 0, y: 160)
    context.scaleBy(x: 1, y: -1)
    let pixels = try #require(context.data).assumingMemoryBound(to: UInt8.self)
    for tick in 0..<60 {
        game.tick = tick
        context.clear(CGRect(x: 0, y: 0, width: 180, height: 160))
        SceneRenderer.sprites(Frame(game), in: context)
        let planted = (137..<142).contains { y in
            (50..<130).contains { x in pixels[(y * 180 + x) * 4 + 3] > 200 }
        }
        try #require(planted)
    }
}
