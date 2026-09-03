import AVFoundation
import AppKit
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
    private let audioRouteSettleDuration: TimeInterval = 0.15

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "FeedbackSounds")

    private init() {
        // Two-note chimes (not a single flat sine) — a soft rising interval
        // reads as "starting", a soft falling one as "closing", matching the
        // gentle confirm/dismiss chimes in Wispr Flow-style dictation apps.
        startData = Self.synthesizeChime(notes: [(587, 0), (784, 0.055)], noteDuration: 0.11)
        stopData  = Self.synthesizeChime(notes: [(784, 0), (523, 0.06)], noteDuration: 0.13)
    }

    /// Проигрывает стартовый сигнал и сразу возвращает, сколько секунд записи
    /// на него придётся.
    ///
    /// Раньше здесь ждали окончания сигнала, и только потом открывался
    /// микрофон: между нажатием и записью проходила треть секунды, начала
    /// слов терялись, а человек считал, что хоткей залипает. Теперь микрофон
    /// открывается сразу, а этот отрезок вырезается из записи перед
    /// распознаванием.
    @discardableResult
    func playStart() -> TimeInterval {
        guard Preferences.shared.dictationSoundEffects else { return 0 }
        playTone(startData)
        logger.notice("Start tone played")
        return Self.startToneDuration + audioRouteSettleDuration
    }

    /// Длительность стартового сигнала, задана синтезом: две ноты по 0.11 с
    /// со сдвигом 0.055 с.
    private static let startToneDuration: TimeInterval = 0.165

    private func stopStartPlayer() {
        startPlayer?.stop()
        startPlayer = nil
    }

    func playStop() {
        guard Preferences.shared.dictationSoundEffects else { return }
        playTone(stopData)
    }

    // MARK: - Playback

    /// Через NSSound, а не AVAudioPlayer.
    ///
    /// Живой ввод держит AVAudioEngine на том же устройстве, и звук,
    /// запущенный через AVAudioPlayer, стартовал успешно, но слышно его не
    /// было ни до запуска движка, ни после. NSSound идёт другим путём и с
    /// движком не спорит.
    private func playTone(_ data: Data?) {
        guard let data, let sound = NSSound(data: data) else { return }
        sound.volume = 0.35
        if !sound.play() { logger.error("Feedback tone did not start playing") }
    }

    private func play(data: Data?, player: inout AVAudioPlayer?) {
        guard let data else { return }
        // Stop any still-playing previous tone first — two overlapping
        // instances (e.g. a rapid double-tap of the hotkey) sum to a much
        // louder, harsher sound than either alone.
        player?.stop()
        do {
            let p = try AVAudioPlayer(data: data, fileTypeHint: AVFileType.wav.rawValue)
            p.volume = 0.18
            p.prepareToPlay()
            let started = p.play()
            player = p
            if !started { logger.error("Feedback tone did not start playing") }
        } catch {
            logger.warning("FeedbackSounds: playback failed: \(error.localizedDescription)")
        }
    }

    // MARK: - Tone synthesis (called once at startup, not on hot path)

    /// Synthesises a short chime from one or more notes played in quick
    /// succession. Each note gets a soft raised-cosine attack (no click) and
    /// an exponential decay (natural "pluck" tail, not a harsh symmetric
    /// fade), plus a quiet octave overtone for a warmer, less bare-sine timbre.
    private static func synthesizeChime(notes: [(frequency: Float, start: Float)], noteDuration: Float) -> Data? {
        let sampleRate = 44_100
        let totalDuration = (notes.map(\.start).max() ?? 0) + noteDuration
        let numSamples = Int(Float(sampleRate) * totalDuration)
        let noteSamples = Int(Float(sampleRate) * noteDuration)
        let attackSamples = max(1, min(300, noteSamples / 6))

        var mix = [Float](repeating: 0, count: numSamples)
        for note in notes {
            let startSample = Int(note.start * Float(sampleRate))
            for i in 0..<noteSamples {
                let sampleIndex = startSample + i
                guard sampleIndex < numSamples else { break }
                let t = Float(i) / Float(sampleRate)
                let attack = i < attackSamples ? (1 - cos(.pi * Float(i) / Float(attackSamples))) / 2 : 1
                let decay = exp(-4.0 * Float(i) / Float(noteSamples))
                let envelope = attack * decay
                let fundamental = sin(2 * .pi * note.frequency * t)
                let overtone = sin(2 * .pi * note.frequency * 2 * t) * 0.2
                mix[sampleIndex] += envelope * (fundamental + overtone) * 0.28
            }
        }

        let samples = mix.map { Int16(max(-1, min(1, $0)) * Float(Int16.max)) }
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
