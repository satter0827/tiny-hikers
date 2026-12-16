import AVFoundation
import HikersCore

/// Short filtered noise transients. Contacts come from the actual footsteps.
public enum Effects {
    static let rate = 24000

    public static func buffer(_ events: [Bool]) -> AVAudioPCMBuffer {
        let samples = max(1, events.count) * rate / Recording.fps
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1)!
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples))!
        pcm.frameLength = pcm.frameCapacity
        let channel = pcm.floatChannelData![0]
        channel.update(repeating: 0, count: samples)
        var seed: UInt32 = 7
        func contact(_ frame: Int, _ volume: Float, _ filter: Float) {
            let start = frame * rate / Recording.fps
            var value: Float = 0
            for i in 0..<min(rate / 16, samples - start) {
                seed = seed &* 1664525 &+ 1013904223
                value += filter * ((Float(seed) / Float(UInt32.max) * 2 - 1) - value)
                channel[start + i] += volume * value * exp(-Float(i) / 245)
            }
        }
        for i in events.indices where events[i] { contact(i, 0.32, 0.28) }
        return pcm
    }

    static func write(_ events: [Bool], to url: URL) throws {
        let file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 64000,
            ])
        try file.write(from: buffer(events))
    }
}
