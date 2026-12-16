import AVFoundation
import HikersCore

/// Short filtered noise transients. Contacts come from the actual footsteps.
public enum Effects {
    static let rate = 24000
    static let samples = rate * Playback.count / Playback.fps

    public static func buffer(_ plan: Expedition) -> AVAudioPCMBuffer {
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 1)!
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples))!
        pcm.frameLength = pcm.frameCapacity
        let channel = pcm.floatChannelData![0]
        channel.update(repeating: 0, count: samples)
        var seed: UInt32 = 7
        func contact(_ frame: Int, _ volume: Float, _ filter: Float) {
            let start = frame * rate / Playback.fps
            var value: Float = 0
            for i in 0..<min(rate / 16, samples - start) {
                seed = seed &* 1664525 &+ 1013904223
                value += filter * ((Float(seed) / Float(UInt32.max) * 2 - 1) - value)
                channel[start + i] += volume * value * exp(-Float(i) / 245)
            }
        }
        var previous = plan.poses(frame: 0)
        for frame in 1..<Playback.photo {
            let poses = plan.poses(frame: frame)
            for (a, b) in zip(previous, poses) where a.stride * b.stride < 0 && abs(a.stride) > 0.09 {
                contact(frame, 0.24, 0.12)
            }
            previous = poses
        }
        contact(Playback.photo, 0.38, 0.92)
        contact(Playback.photo + 2, 0.28, 0.65)
        return pcm
    }

    static func write(_ plan: Expedition, to url: URL) throws {
        let file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 64000,
            ])
        try file.write(from: buffer(plan))
    }
}
