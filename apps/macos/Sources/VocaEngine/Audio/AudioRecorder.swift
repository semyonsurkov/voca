import Foundation
import os

@MainActor
final class AudioRecorder {
    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "AudioRecorder")
    var onRMSLevel: ((Float) -> Void)?
    private var capture: MicCapture?
    private var buffer: AudioRecordingBuffer?
    private var startedAt: Date?
    private let sampleRate = AudioFormat.sampleRate
    private let minDuration: TimeInterval = 0.5

    func startRecording(microphoneUID: String?, opensSettingsOnDenial: Bool = true) async throws {
        guard capture == nil else { return }
        let buffer = AudioRecordingBuffer()
        self.buffer = buffer
        let capture = MicCapture(
            targetSampleRate: sampleRate,
            microphoneUID: microphoneUID,
            opensSettingsOnDenial: opensSettingsOnDenial
        ) { [weak self] samples in
            buffer.append(samples)
            let rms = Self.rms(of: samples)
            Task { @MainActor in self?.onRMSLevel?(rms) }
        }
        self.capture = capture
        self.startedAt = Date()
        do { try await capture.start() } catch {
            self.capture = nil
            self.buffer = nil
            throw error
        }
    }

    func stopRecording() async throws -> RecordingResult? {
        guard let capture, let buffer else { return nil }
        _ = await capture.stopAndDrain()
        let heldFor = startedAt.map { Date().timeIntervalSince($0) } ?? 0
        self.capture = nil
        self.buffer = nil
        self.startedAt = nil
        let samples = buffer.finish()
        let duration = Double(samples.count) / Double(sampleRate)
        // Пустой захват при коротком нажатии это случайное касание клавиш, а не
        // отказ микрофона: устройство просто не успело отдать первый буфер.
        // Отказом это считается только тогда, когда клавиши держали достаточно
        // долго и звука всё равно нет.
        guard !samples.isEmpty else {
            if heldFor < minDuration {
                logger.notice("Hotkey held \(heldFor, format: .fixed(precision: 2))s, nothing captured, discarded")
                return nil
            }
            throw AudioRecorderError.recorderUnavailable
        }
        guard duration >= minDuration else { return nil }
        let analysed = await Task.detached { [sampleRate] in
            let detector = SpeechDetector()
            detector.feed(samples: samples, sampleRate: sampleRate)
            let result = RecordingResult(
                audioData: RecordingResult.wavData(from: samples, sampleRate: sampleRate),
                duration: duration,
                hasSpeech: detector.hasSpeech
            )
            return (result, detector.summary)
        }.value
        // Отброшенная запись должна объясняться числами: раньше в журнал уходило
        // только «Речь не обнаружена», и отличить тихий микрофон от неверного
        // порога было нечем.
        logger.notice("Speech check: \(analysed.0.hasSpeech ? "speech" : "silence", privacy: .public), \(analysed.1, privacy: .public)")
        return analysed.0
    }

    func forceStop() {
        _ = capture?.stop()
        capture = nil
        buffer = nil
    }

    /// Останавливает захват, не разбирая запись. Движок просит это на `cancel`
    /// и на завершении: расшифровка не нужна, а микрофон обязан освободиться
    /// до выхода из процесса.
    func cancelRecording() async {
        if let capture {
            _ = await capture.stopAndDrain()
        }
        capture = nil
        buffer = nil
        startedAt = nil
    }

    nonisolated private static func rms(of samples: [Float]) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for sample in samples { sum += sample * sample }
        return (sum / Float(samples.count)).squareRoot()
    }
}

enum AudioRecorderError: LocalizedError {
    case recorderUnavailable

    var errorDescription: String? {
        switch self {
        case .recorderUnavailable:
            return String(
                localized: "Микрофон не передал звук. Проверьте устройство ввода в настройках звука.",
                locale: EngineLocale.current
            )
        }
    }
}
