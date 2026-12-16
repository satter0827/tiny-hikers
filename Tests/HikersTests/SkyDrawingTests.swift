import CoreLocation
import Foundation
@testable import HikersCore
import HikersRendering
@testable import HikersUI
import SwiftUI
import Testing

private let zone = TimeZone(identifier: "Asia/Tokyo")!

private func instant(_ iso: String) -> Date {
    ISO8601DateFormatter().date(from: iso)!
}

@MainActor @Test func skyFollowsWallClockAndIgnoresStaleFixes() {
    let date = instant("2026-12-31T14:59:00Z")
    let clock = SkyClock(date: date, zone: zone)
    let before = clock.sky
    clock.tick(date.addingTimeInterval(45))
    #expect(clock.sky == before)
    clock.tick(date.addingTimeInterval(60))
    #expect(clock.sky.almanac.motif == .mochi)
    clock.tick(date)
    #expect(clock.sky == before)
    let fixed = SkyClock(zone: zone, fixed: date)
    fixed.activate(local: true, zone: zone)
    fixed.tick(date.addingTimeInterval(600))
    #expect(fixed.unavailable && fixed.sky == before)
    fixed.activate(local: false, zone: TimeZone(secondsFromGMT: 12 * 3600)!)
    #expect(!fixed.unavailable && fixed.sky.almanac.motif == .mochi)
    let sample = CLLocation(
        coordinate: CLLocationCoordinate2D(latitude: 26.2167, longitude: 127.6667),
        altitude: 0, horizontalAccuracy: 1000, verticalAccuracy: -1, timestamp: date)
    #expect(SkyClock.approximate(sample, at: date) == SkyPlace(latitude: 26.2, longitude: 127.7))
    #expect(SkyClock.approximate(sample, at: date.addingTimeInterval(3600)) == nil)
}

@Test func skyAlwaysLeavesThePhotoAndControlsClear() {
    let safe = CGRect(x: 0, y: 91, width: 390, height: 645)
    for (picture, hasMark) in [
        (CGRect(x: 0, y: 200, width: 390, height: 390), true),
        (CGRect(x: 0, y: 125, width: 390, height: 575), false),
        (CGRect(x: 0, y: 0, width: 390, height: 844), false),
        (CGRect(x: -140, y: -180, width: 710, height: 1260), false),
        (CGRect(x: 80, y: 0, width: 230, height: 840), true),
        (CGRect(x: 0, y: -1100, width: 390, height: 390), true),
        (CGRect(x: 780, y: 0, width: 390, height: 844), true),
    ] {
        let layout = SkyLayout(
            size: CGSize(width: 390, height: 844), safe: safe, photo: picture, opening: false)
        #expect((layout.ornament != nil) == hasMark)
        if let rect = layout.ornament {
            #expect(!picture.intersects(rect) && safe.contains(rect))
        }
    }
    #expect(SkyLayout(size: .zero, safe: .zero, photo: .zero, opening: true).ornament == nil)
}

@Test func skyDrawsAtEverySizeAndRespectsReducedMotion() throws {
    for item in Motif.allCases { #expect(item.sprite.width > 4 && item.sprite.height > 4) }
    for size in [CGSize(width: 390, height: 844), CGSize(width: 844, height: 390)] {
        let field = Field.opening(in: size, insets: .init())
        let layout = SkyLayout(
            size: size, safe: CGRect(origin: .zero, size: size).insetBy(dx: 10, dy: 60),
            photo: field.printRect, opening: true)
        let spot = try #require(layout.ornament)
        #expect(!field.printRect.intersects(spot))
        let point = CGPoint(x: spot.midX, y: spot.midY)
        func draw(_ iso: String, _ time: Double, quiet: Bool = false, touch: Bool = false) throws -> Data {
            let sky = Sky(at: instant(iso), zone: zone)
            let value = Landscape(
                sky: sky, layout: layout, time: time, touch: touch ? .init(point: point, age: 0.4) : nil,
                quiet: quiet)
            let c = try #require(
                CGContext(
                    data: nil, width: Int(size.width), height: Int(size.height),
                    bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            value.draw(in: c)
            return Data(bytes: try #require(c.data), count: c.bytesPerRow * c.height)
        }
        let morning = "2026-04-29T00:00:00Z"
        let day = try draw(morning, 0)
        for iso in [
            "2026-07-07T13:00:00Z", "2026-09-25T11:00:00Z", "2026-08-12T12:00:00Z", "2026-12-24T07:33:00Z",
        ] {
            let scene = try draw(iso, 0)
            #expect(scene != day)
        }
        let still = try draw(morning, 0, quiet: true)
        let later = try draw(morning, 5, quiet: true, touch: true)
        #expect(still == later)
        let touched = try draw(morning, 0, touch: true)
        #expect(touched != day)
    }
}

@Test func skyGreetingsNeverChangeTheRecordedActors() throws {
    var game = Simulation.onFrame(seed: 1)
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = zone
    let start = instant("2026-01-01T03:00:00Z")
    for index in game.actors.indices { game.actors[index].action = .idle }
    #expect(SeasonalGesture(frame: Frame(game), day: Almanac(at: start, zone: zone), quiet: false) == nil)
    game.tick = 5 * Simulation.frequency
    let frame = Frame(game)
    var recording = Recording()
    recording.record(game)
    let clip = recording.capture(game)
    let scene = SceneRenderer(Artwork.background(.flan))
    func pixels(_ frame: Frame) throws -> Data {
        let bytes = scene.bitmap(frame: frame, width: 320, height: 320)?.dataProvider?.data
        return try #require(bytes) as Data
    }
    let original = try pixels(frame)
    for n in 0..<365 {
        let day = Almanac(at: calendar.date(byAdding: .day, value: n, to: start)!, zone: zone)
        let pose = try #require(SeasonalGesture(frame: frame, day: day, quiet: false))
        let shown = frame.showing(pose.actor)
        #expect(shown.actors.contains(pose.actor))
        if day.festival?.today == true {
            switch day.motif {
            case .mask: #expect(pose.item == .bean)
            case .cake: #expect(pose.item == .strawberry)
            case .mochi:
                let posed = try pixels(shown)
                #expect(posed != original)
            default: break
            }
        }
        #expect(recording.capture(game) == clip)
    }
    let saved = try pixels(#require(recording.capture(game).last))
    #expect(saved == original)
    let day = Almanac(at: start, zone: zone)
    #expect(SeasonalGesture(frame: frame, day: day, quiet: true) == nil)
    for i in game.actors.indices { game.actors[i].responding = true }
    #expect(SeasonalGesture(frame: Frame(game), day: day, quiet: false) == nil)
}
