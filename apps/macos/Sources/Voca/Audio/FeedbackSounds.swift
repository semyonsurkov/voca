import AVFoundation
import os

/// Plays start/stop feedback tones for dictation.
/// Tones are synthesised once at init and cached — no per-play synthesis on the main thread.
@MainActor
final class FeedbackSounds {
    static let shared = FeedbackSounds()

    private var startPlayer: AVAudioPlayer?
    private var stopPlayer: AVAudioPlayer?

    // Pre-synthesised data — built once, reused every play
    private let startData: Data?
    private let stopData: Data?

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "FeedbackSounds")

    private init() {
        startData = Self.synthesizeTone(frequency: 880, duration: 0.1)
        stopData  = Self.synthesizeTone(frequency: 660, duration: 0.12)
    }

    func playStart() {
        guard Preferences.shared.dictationSoundEffects else { return }
        play(data: startData, player: &startPlayer)
    }

    func playStop() {
        guard Preferences.shared.dictationSoundEffects else { return }
        play(data: stopData, player: &stopPlayer)
    }

    // MARK: - Playback

    private func play(data: Data?, player: inout AVAudioPlayer?) {
        guard let data else { return }
        do {
            let p = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
            p.volume = 0.35
            p.play()
            player = p
        } catch {
            logger.warning("FeedbackSounds: playback failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Tone synthesis (called once at startup, not on hot path)

    private static func synthesizeTone(frequency: Float, duration: Float) -> Data? {
        let sampleRate = 44_100
        let numSamples = Int(Float(sampleRate) * duration)
        let fadeFrames = min(200, numSamples / 4)

        var samples = [Int16](repeating: 0, count: numSamples)
        for i in 0..<numSamples {
            let t = Float(i) / Float(sampleRate)
            var amp: Float = 0.4
            if i < fadeFrames {
                amp *= Float(i) / Float(fadeFrames)
            } else if i > numSamples - fadeFrames {
                amp *= Float(numSamples - i) / Float(fadeFrames)
            }
            samples[i] = Int16(amp * sin(2 * .pi * frequency * t) * Float(Int16.max))
        }
        return buildWAV(samples: samples, sampleRate: sampleRate)
    }

    private static func buildWAV(samples: [Int16], sampleRate: Int) -> Data? {
        var data = Data()
        let dataSize = samples.count * 2
        func le<T: FixedWidthInteger>(_ v: T) { withUnsafeBytes(of: v.littleEndian) { data.append(contentsOf: $0) } }

        data.append(contentsOf: "RIFF".utf8); le(UInt32(36 + dataSize))
        data.append(contentsOf: "WAVE".utf8)
        data.append(contentsOf: "fmt ".utf8); le(UInt32(16)); le(UInt16(1)); le(UInt16(1))
        le(UInt32(sampleRate)); le(UInt32(sampleRate * 2)); le(UInt16(2)); le(UInt16(16))
        data.append(contentsOf: "data".utf8); le(UInt32(dataSize))
        for s in samples { le(s) }
        return data
    }
}
