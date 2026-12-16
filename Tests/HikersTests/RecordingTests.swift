import CoreGraphics
import HikersCore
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
