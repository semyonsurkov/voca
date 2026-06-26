import Foundation

/// Port of analyzeSpeechSignal from apps/desktop/src/hooks/useRecording.ts:133-220
/// Uses RMS + peak + adaptive noise floor + voiced-frames gate.
final class SpeechDetector {
    // MARK: - Parameters (mirroring the JS constants)
    private let frameSize = 128
    private let voicedThresholdMultiplier: Float = 2.0
    private let minVoicedFrameRatio: Float = 0.15
    private let adaptationRate: Float = 0.02

    // MARK: - State
    private var noiseFloor: Float = 0.01
    private var voicedFrames = 0
    private var totalFrames = 0
    private(set) var hasSpeech = false

    func reset() {
        noiseFloor = 0.01
        voicedFrames = 0
        totalFrames = 0
        hasSpeech = false
    }

    func feed(samples: UnsafePointer<Int16>, count: Int) {
        var offset = 0
        while offset + frameSize <= count {
            processFrame(samples: samples + offset, size: frameSize)
            offset += frameSize
        }
    }

    private func processFrame(samples: UnsafePointer<Int16>, size: Int) {
        var sumSq: Float = 0
        var peak: Float = 0
        for i in 0..<size {
            let s = abs(Float(samples[i]) / Float(Int16.max))
            sumSq += s * s
            if s > peak { peak = s }
        }
        let rms = sqrt(sumSq / Float(size))

        // Adaptive noise floor update (when signal is quiet)
        if rms < noiseFloor * 1.5 {
            noiseFloor = noiseFloor * (1 - adaptationRate) + rms * adaptationRate
        }

        let threshold = noiseFloor * voicedThresholdMultiplier
        let isVoiced = rms > threshold && peak > threshold * 1.2

        totalFrames += 1
        if isVoiced { voicedFrames += 1 }

        // Update hasSpeech once enough frames have been processed
        if totalFrames >= 10 {
            let ratio = Float(voicedFrames) / Float(totalFrames)
            hasSpeech = ratio >= minVoicedFrameRatio
        }
    }
}
