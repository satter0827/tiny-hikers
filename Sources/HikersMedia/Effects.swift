import AVFoundation
import HikersCore

/// Short filtered noise transients. Contacts come from the actual footsteps.
public enum Effects {
    static let rate = 24000
    private static let frames = Recording.fps / 5

    // Filtered noise with a short envelope for each material. The same samples feed the player and the movie.
    private static func transient(_ kind: SoundEvent.Kind) -> [Float] {
        let filter: Float, decay: Float, gain: Float, attack: Float, second: Int
        switch kind {
        case .step: (filter, decay, gain, attack, second) = (0.42, 145, 0.075, 12, 0)
        case .wood: (filter, decay, gain, attack, second) = (0.16, 540, 0.19, 38, 185)
        case .land: (filter, decay, gain, attack, second) = (0.11, 465, 0.32, 22, 0)
        case .chew: (filter, decay, gain, attack, second) = (0.64, 275, 0.09, 82, 1190)
        case .rope: (filter, decay, gain, attack, second) = (0.31, 690, 0.17, 180, 310)
        case .bounce: (filter, decay, gain, attack, second) = (0.09, 560, 0.36, 15, 120)
        case .catching: (filter, decay, gain, attack, second) = (0.26, 305, 0.21, 36, 115)
        case .spring: (filter, decay, gain, attack, second) = (0.12, 830, 0.33, 40, 470)
        case .seesaw: (filter, decay, gain, attack, second) = (0.33, 370, 0.21, 16, 425)
        case .grab: (filter, decay, gain, attack, second) = (0.45, 555, 0.12, 220, 0)
        case .throwing: (filter, decay, gain, attack, second) = (0.15, 990, 0.23, 620, 0)
        case .pop: (filter, decay, gain, attack, second) = (0.83, 205, 0.21, 6, 0)
        }
        var result = [Float](repeating: 0, count: rate * frames / Recording.fps)
        var seed: UInt32 = 143
        var value: Float = 0
        func envelope(_ t: Int) -> Float {
            guard t >= 0 else { return 0 }
            return min(1, Float(t) / attack) * exp(-Float(t) / decay)
        }
        for i in result.indices {
            seed = seed &* 1664525 &+ 1013904223
            value += filter * (Float(seed) / Float(UInt32.max) * 2 - 1 - value)
            let echo = second == 0 ? 0 : 0.62 * envelope(i - second)
            result[i] = value * gain * (envelope(i) + echo)
        }
        return result
    }

    private static let samples = SoundEvent.Kind.allCases.map(transient)
    public static func playback(_ events: [SoundEvent]) -> AVAudioPCMBuffer {
        buffer([events] + Array(repeating: [], count: frames - 1))
    }

    public static func buffer(_ events: [[SoundEvent]]) -> AVAudioPCMBuffer {
        let count = max(1, events.count) * rate / Recording.fps
        let format = AVAudioFormat(standardFormatWithSampleRate: Double(rate), channels: 2)!
        let pcm = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count))!
        pcm.frameLength = pcm.frameCapacity
        let channels = pcm.floatChannelData!
        for c in 0..<2 { channels[c].update(repeating: 0, count: count) }
        for (frame, events) in events.enumerated() {
            let start = frame * rate / Recording.fps
            for sound in SoundEvent.mix(events) {
                let wave = samples[sound.kind.rawValue]
                for c in 0..<2 {
                    let volume = Float(sound.strength * (0.78 + (c == 0 ? -0.22 : 0.22) * sound.pan))
                    for i in 0..<min(wave.count, count - start) {
                        channels[c][start + i] += wave[i] * volume
                    }
                }
            }
        }
        return pcm
    }

    static func write(_ events: [[SoundEvent]], to url: URL) throws {
        let file = try AVAudioFile(
            forWriting: url,
            settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: rate, AVNumberOfChannelsKey: 2,
                AVEncoderBitRateKey: 64000,
            ])
        try file.write(from: buffer(events))
    }
}
