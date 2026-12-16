import HikersCore
import Testing

@Test func clockUsesElapsedTime() {
    var state = Playback(now: 10)
    state.update(now: 11.5)
    #expect(state.frame == 45)
    state.update(now: 18)
    #expect(state.frame == 0)
    state.update(now: 34.5)
    #expect(state.frame == 15)
}

@Test func seekRateAndReplay() {
    var state = Playback(now: 0)
    state.seek(64)
    state.update(now: 30)
    #expect(!state.playing && state.frame == 64)
    state.play(now: 40)
    state.setRate(0.5, now: 41)
    #expect(state.frame == 94)
    state.update(now: 43)
    #expect(state.frame == 124)
    state.setRate(0, now: 43)
    #expect(state.rate == 0.5)
    state.play(now: 45, restart: true)
    #expect(state.frame == 0 && state.playing)
}

@Test func onceStopsAtPhoto() {
    var state = Playback(now: 0)
    state.loops = false
    state.update(now: 8)
    #expect(state.frame == 239 && !state.playing)
    state.play(now: 8)
    #expect(state.frame == 0 && state.playing)
    state.seek(-10)
    #expect(state.frame == 0)
    state.seek(999)
    #expect(state.frame == 239)
}
