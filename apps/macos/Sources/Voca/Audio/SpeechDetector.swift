import Foundation

/// Решает, есть ли в записи речь, чтобы не отдавать модели тишину: на тишине
/// пакетная модель не молчит, а выдаёт правдоподобную выдуманную фразу.
///
/// Порт `analyzeSpeechSignal` из `apps/desktop/src/hooks/useRecording.ts`:
/// среднеквадратичный уровень, пик, подстраивающийся порог шума и доля
/// озвученных кадров.
final class SpeechDetector {
    private let frameSize = 128
    private let voicedThresholdMultiplier: Float = 2.0
    private let minVoicedFrameRatio: Float = 0.15
    private let adaptationRate: Float = 0.02
    /// Сколько озвученного звука достаточно, чтобы признать речь независимо от
    /// доли. Доля наказывает короткую фразу, обрамлённую паузами: человек
    /// нажимает клавишу, собирается с мыслью, говорит секунду и отпускает, и
    /// озвученных кадров оказывается меньше пятнадцати процентов записи, хотя
    /// речь громкая и разборчивая.
    private let minVoicedSeconds: Float = 0.25

    private var noiseFloor: Float = 0.01
    private var voicedFrames = 0
    private var totalFrames = 0
    private var peakLevel: Float = 0
    private(set) var hasSpeech = false

    /// Что видел детектор. Нужно журналу: отброшенная запись должна
    /// объясняться числами, а не догадками.
    var summary: String {
        let ratio = totalFrames > 0 ? Float(voicedFrames) / Float(totalFrames) : 0
        return String(
            format: "peak %.4f, noise floor %.4f, voiced %d/%d (%.2f)",
            peakLevel, noiseFloor, voicedFrames, totalFrames, ratio
        )
    }

    func reset() {
        noiseFloor = 0.01
        voicedFrames = 0
        totalFrames = 0
        peakLevel = 0
        hasSpeech = false
    }

    func feed(samples: [Float], sampleRate: Int) {
        var offset = 0
        while offset + frameSize <= samples.count {
            processFrame(samples[offset..<(offset + frameSize)])
            offset += frameSize
        }
        evaluate(sampleRate: sampleRate)
    }

    private func processFrame(_ frame: ArraySlice<Float>) {
        var sumSq: Float = 0
        var peak: Float = 0
        for sample in frame {
            let level = abs(sample)
            sumSq += level * level
            if level > peak { peak = level }
        }
        let rms = sqrt(sumSq / Float(frame.count))
        if peak > peakLevel { peakLevel = peak }

        if rms < noiseFloor * 1.5 {
            noiseFloor = noiseFloor * (1 - adaptationRate) + rms * adaptationRate
        }

        let threshold = noiseFloor * voicedThresholdMultiplier
        totalFrames += 1
        if rms > threshold && peak > threshold * 1.2 { voicedFrames += 1 }
    }

    /// Речью считается запись, где озвученных кадров либо заметная доля, либо
    /// достаточная суммарная длительность. Одной доли мало по причине, описанной
    /// у `minVoicedSeconds`.
    private func evaluate(sampleRate: Int) {
        guard totalFrames >= 10 else { hasSpeech = false; return }
        let ratio = Float(voicedFrames) / Float(totalFrames)
        let voicedSeconds = Float(voicedFrames * frameSize) / Float(sampleRate)
        hasSpeech = ratio >= minVoicedFrameRatio || voicedSeconds >= minVoicedSeconds
    }
}
