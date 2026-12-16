import AVFoundation
import HikersCore
import HikersMedia

@MainActor final class Sound {
    private var player: AVAudioPlayer?
    private var revision: Int?

    func update(_ studio: Studio, enabled: Bool) {
        guard enabled, studio.playback.playing, let plan = studio.current.renderer?.plan else {
            player?.pause()
            return
        }
        if revision != studio.revision {
            let buffer = Effects.buffer(plan)
            do {
                let directory = try ExportFiles.current.createDirectory()
                defer { try? FileManager.default.removeItem(at: directory) }
                let url = directory.appendingPathComponent("effects.caf")
                try AVAudioFile(forWriting: url, settings: buffer.format.settings).write(from: buffer)
                player = try AVAudioPlayer(data: Data(contentsOf: url))
                player?.enableRate = true
                revision = studio.revision
            } catch { player = nil }
        }
        player?.rate = Float(studio.playback.rate)
        player?.numberOfLoops = studio.playback.loops ? -1 : 0
        player?.currentTime = Double(studio.playback.frame) / Double(Playback.fps)
        player?.play()
    }

    func stop() { player?.stop() }
}
