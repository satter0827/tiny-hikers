import AVFoundation
import HikersMedia

@MainActor final class Sound {
    private var player: AVAudioPlayer?

    func play() {
        if player == nil {
            do {
                let directory = try ExportFiles.current.createDirectory()
                defer { try? FileManager.default.removeItem(at: directory) }
                let url = directory.appendingPathComponent("step.caf")
                let pcm = Effects.buffer([true, false])
                try AVAudioFile(forWriting: url, settings: pcm.format.settings).write(from: pcm)
                player = try AVAudioPlayer(data: Data(contentsOf: url))
            } catch { return }
        }
        player?.currentTime = 0
        player?.play()
    }

    func stop() { player?.stop() }
}
