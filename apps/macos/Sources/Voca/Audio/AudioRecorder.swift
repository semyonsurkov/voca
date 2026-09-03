import Foundation
@preconcurrency import AVFoundation
import os

/// Captures audio from the default input device using AVAudioEngine.
/// Produces a WAV file (PCM, mono, 16kHz) suitable for Groq Whisper.
///
/// Engine-per-recording: a fresh AVAudioEngine is created on each startRecording()
/// and released after stopRecording() — guarantees the mic indicator clears.
///
/// NOT @MainActor: the AVAudioEngine tap runs on a realtime audio thread.
/// Thread-safety is handled via NSLock for all shared mutable state.
final class AudioRecorder: @unchecked Sendable {
    var onRMSLevel: ((Float) -> Void)?

    private let minDuration: TimeInterval = 0.5
    private let targetSampleRate: Double = 16_000
    private let lock = NSLock()
    private let recorderQueue = DispatchQueue(label: "com.semyonsurkov.voca.audio-recorder")
    private var _recorder: AVAudioRecorder?
    private var _outputURL: URL?
    private var _startTime: Date?
    private var _isRecording = false
    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "AudioRecorder")

    var isRecording: Bool {
        lock.lock(); defer { lock.unlock() }
        return _isRecording
    }

    func startRecording() throws {
        lock.lock()
        guard !_isRecording else { lock.unlock(); return }
        lock.unlock()

        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("wav")

        let settings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: targetSampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false,
            AVLinearPCMIsBigEndianKey: false
        ]
        let recorder = try AVAudioRecorder(url: tmpURL, settings: settings)
        recorder.isMeteringEnabled = true
        guard recorder.prepareToRecord(), recorder.record() else {
            try? FileManager.default.removeItem(at: tmpURL)
            throw AudioRecorderError.recorderUnavailable
        }

        lock.lock()
        _recorder = recorder
        _outputURL = tmpURL
        _startTime = Date()
        _isRecording = true
        lock.unlock()

        logger.info("AudioRecorder: recording started")
    }

    func stopRecording() throws -> RecordingResult? {
        lock.lock()
        guard _isRecording else { lock.unlock(); return nil }
        let elapsed = Date().timeIntervalSince(_startTime ?? Date())
        _isRecording = false
        let url = _outputURL
        let recorder = _recorder
        _recorder = nil
        lock.unlock()

        recorderQueue.sync { recorder?.stop() }

        defer { cleanupTmp(url: url) }

        guard elapsed >= minDuration, let url else { return nil }
        let data = try Data(contentsOf: url)
        logger.info("AudioRecorder: stopped, duration=\(elapsed, format: .fixed(precision: 2))s bytes=\(data.count)")
        return RecordingResult(audioData: data, duration: elapsed, hasSpeech: true)
    }

    func forceStop() {
        lock.lock()
        guard _isRecording else { lock.unlock(); return }
        _isRecording = false
        let recorder = _recorder
        let url = _outputURL
        _recorder = nil
        _outputURL = nil
        lock.unlock()

        recorderQueue.sync { recorder?.stop() }
        if let url { try? FileManager.default.removeItem(at: url) }
        logger.info("AudioRecorder: force-stopped (app terminating)")
    }

    private func cleanupTmp(url: URL?) {
        guard let url else { return }
        lock.lock(); _outputURL = nil; lock.unlock()
        try? FileManager.default.removeItem(at: url)
    }

}

// MARK: - Supporting types

struct RecordingResult {
    let audioData: Data
    let duration: TimeInterval
    let hasSpeech: Bool
    /// Начало записи, на которое пришёлся стартовый сигнал. Вырезается перед
    /// распознаванием, иначе сигнал попадёт в звук для модели.
    var leadingTrimSeconds: TimeInterval = 0
}

enum AudioRecorderError: LocalizedError {
    case formatUnavailable
    case converterUnavailable
    case recorderUnavailable

    var errorDescription: String? {
        let locale = LocalizationManager.currentLocale
        switch self {
        case .formatUnavailable:
            return String(localized: "Не удалось создать аудиоформат для записи", locale: locale)
        case .converterUnavailable:
            return String(localized: "Не удалось инициализировать аудио-конвертер", locale: locale)
        case .recorderUnavailable:
            return String(localized: "Не удалось запустить запись с микрофона", locale: locale)
        }
    }
}
