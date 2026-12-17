import AVFoundation
import HikersMedia
import HikersCore

@MainActor final class Sound {
    private let engine = AVAudioEngine()
    private var players: [AVAudioPlayerNode] = []
    private var cursor = 0

    func play(_ events: [SoundEvent]) {
        guard !events.isEmpty else { return }
        let pcm = Effects.playback(events)
        do {
            if players.isEmpty {
                #if os(iOS)
                    try AVAudioSession.sharedInstance().setCategory(.ambient)
                #endif
                for _ in 0..<SoundEvent.voices {
                    let node = AVAudioPlayerNode()
                    engine.attach(node)
                    engine.connect(node, to: engine.mainMixerNode, format: pcm.format)
                    players.append(node)
                }
            }
            if !engine.isRunning { try engine.start() }
            let player = players[cursor]
            cursor = (cursor + 1) % players.count
            player.stop()
            player.scheduleBuffer(pcm)
            player.play()
        } catch { stop() }
    }

    func stop() {
        for player in players { player.stop() }
        engine.stop()
    }
}
