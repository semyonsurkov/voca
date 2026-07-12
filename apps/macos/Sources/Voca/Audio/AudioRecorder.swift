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
    // MARK: - Public state (read from MainActor via callbacks)
    var onRMSLevel: ((Float) -> Void)?   // called from audio thread — dispatch to main yourself

    // MARK: - Constants
    private let minDuration: TimeInterval = 0.5
    private let targetSampleRate: Double = 16_000
    private let outputChannels: AVAudioChannelCount = 1
    private let tapBufferSize: AVAudioFrameCount = 4096

    // MARK: - Per-recording state (protected by lock)
    private let lock = NSLock()
    private var _engine: AVAudioEngine?     // nil between recordings
    private var _outputFile: AVAudioFile?
    private var _outputURL: URL?
    private var _startTime: Date?
    private var _isRecording = false
    private var _isStarting = false         // TOCTOU guard: prevents double-start between lock drops
    private var _isRestarting = false
    private var _configurationObserver: NSObjectProtocol?

    // MARK: - VAD helper (accessed only from audio thread tap)
    private let speechDetector = SpeechDetector()

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "AudioRecorder")

    var isRecording: Bool {
        lock.lock(); defer { lock.unlock() }
        return _isRecording
    }

    // MARK: - Start

    func startRecording() throws {
        lock.lock()
        guard !_isRecording && !_isStarting else { lock.unlock(); return }
        _isStarting = true
        lock.unlock()

        // Fresh engine each recording — guarantees mic indicator clears on stop
        let engine = AVAudioEngine()

        let tmpURL = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString)
            .appendingPathExtension("wav")

        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)

        guard let monoFormat = AVAudioFormat(
            commonFormat: .pcmFormatInt16,
            sampleRate: targetSampleRate,
            channels: outputChannels,
            interleaved: true
        ) else {
            lock.lock(); _isStarting = false; lock.unlock()
            throw AudioRecorderError.formatUnavailable
        }

        guard AVAudioConverter(from: inputFormat, to: monoFormat) != nil else {
            lock.lock(); _isStarting = false; lock.unlock()
            throw AudioRecorderError.converterUnavailable
        }

        let file: AVAudioFile
        do {
            file = try AVAudioFile(
                forWriting: tmpURL,
                settings: monoFormat.settings,
                commonFormat: .pcmFormatInt16,
                interleaved: true
            )
        } catch {
            lock.lock(); _isStarting = false; lock.unlock()
            throw error
        }

        lock.lock()
        _isStarting = false
        _engine = engine
        _outputFile = file
        _outputURL = tmpURL
        _startTime = Date()
        _isRecording = true
        speechDetector.reset()
        lock.unlock()

        try installInputTap(on: engine, monoFormat: monoFormat)

        let observer = NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange,
            object: engine,
            queue: nil
        ) { [weak self, weak engine] _ in
            guard let self, let engine else { return }
            // Apple posts this on an internal audio queue. Reconfigure later;
            // tearing the engine down inside the callback can deadlock.
            self.scheduleEngineRecovery(engine: engine, monoFormat: monoFormat, attempt: 0)
        }
        lock.lock()
        _configurationObserver = observer
        lock.unlock()

        do {
            engine.prepare()
            try engine.start()
        } catch {
            lock.lock()
            _isRecording = false
            _outputFile = nil
            _outputURL = nil
            _engine = nil
            _configurationObserver = nil
            lock.unlock()
            NotificationCenter.default.removeObserver(observer)
            engine.inputNode.removeTap(onBus: 0)
            logger.error("AudioRecorder: engine.start() failed: \(error.localizedDescription)")
            throw error
        }

        logger.info("AudioRecorder: recording started")
    }

    // MARK: - Stop (synchronous — call from background task)

    func stopRecording() throws -> RecordingResult? {
        lock.lock()
        guard _isRecording else { lock.unlock(); return nil }
        let elapsed = Date().timeIntervalSince(_startTime ?? Date())
        _isRecording = false
        _outputFile = nil   // flushes + closes AVAudioFile
        let url = _outputURL
        let engine = _engine
        let observer = _configurationObserver
        _configurationObserver = nil
        _engine = nil       // will be deallocated after this scope
        lock.unlock()

        if let observer { NotificationCenter.default.removeObserver(observer) }

        // removeTap first — ensures no more feed() calls on speechDetector
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        // engine goes out of scope → deallocated → mic indicator clears

        // Read hasSpeech AFTER tap is removed to avoid data race with feed()
        let hasSpeech = speechDetector.hasSpeech

        logger.info("AudioRecorder: stopped, duration=\(elapsed, format: .fixed(precision: 2))s hasSpeech=\(hasSpeech)")

        defer { cleanupTmp(url: url) }

        guard elapsed >= minDuration, let url else { return nil }
        let data = try Data(contentsOf: url)
        return RecordingResult(audioData: data, duration: elapsed, hasSpeech: hasSpeech)
    }

    // MARK: - Emergency stop (synchronous, no result — for app termination)

    func forceStop() {
        lock.lock()
        guard _isRecording else { lock.unlock(); return }
        _isRecording = false
        _outputFile = nil
        let engine = _engine
        let observer = _configurationObserver
        _configurationObserver = nil
        let url = _outputURL
        _engine = nil
        _outputURL = nil
        lock.unlock()

        if let observer { NotificationCenter.default.removeObserver(observer) }

        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        if let url { try? FileManager.default.removeItem(at: url) }
        logger.info("AudioRecorder: force-stopped (app terminating)")
    }

    // MARK: - Helpers

    private func installInputTap(on engine: AVAudioEngine, monoFormat: AVAudioFormat) throws {
        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        guard inputFormat.sampleRate > 0, inputFormat.channelCount > 0,
              let converter = AVAudioConverter(from: inputFormat, to: monoFormat) else {
            throw AudioRecorderError.converterUnavailable
        }

        inputNode.installTap(onBus: 0, bufferSize: tapBufferSize, format: inputFormat) { [weak self] buffer, _ in
            guard let self else { return }
            let capacity = AVAudioFrameCount(
                Double(buffer.frameLength) * self.targetSampleRate / inputFormat.sampleRate
            )
            guard let converted = AVAudioPCMBuffer(pcmFormat: monoFormat, frameCapacity: capacity) else { return }
            var convError: NSError?
            let status = converter.convert(to: converted, error: &convError) { _, outStatus in
                outStatus.pointee = .haveData
                return buffer
            }
            guard status != .error else { return }

            self.lock.lock()
            let file = self._outputFile
            self.lock.unlock()
            try? file?.write(from: converted)

            if let channelData = converted.int16ChannelData?[0] {
                let frames = Int(converted.frameLength)
                self.speechDetector.feed(samples: channelData, count: frames)
                self.onRMSLevel?(Self.computeRMS(samples: channelData, count: frames))
            }
        }
    }

    private func scheduleEngineRecovery(
        engine: AVAudioEngine,
        monoFormat: AVAudioFormat,
        attempt: Int
    ) {
        lock.lock()
        let shouldRecover = _isRecording && _engine === engine && (!_isRestarting || attempt > 0)
        if shouldRecover { _isRestarting = true }
        lock.unlock()
        guard shouldRecover else { return }

        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + 0.12) { [weak self] in
            guard let self else { return }
            do {
                engine.stop()
                engine.inputNode.removeTap(onBus: 0)
                try self.installInputTap(on: engine, monoFormat: monoFormat)
                engine.prepare()
                try engine.start()
                self.lock.lock(); self._isRestarting = false; self.lock.unlock()
                self.logger.info("AudioRecorder: engine recovered after configuration change")
            } catch {
                if attempt < 4 {
                    self.scheduleEngineRecovery(engine: engine, monoFormat: monoFormat, attempt: attempt + 1)
                } else {
                    self.lock.lock(); self._isRestarting = false; self.lock.unlock()
                    self.logger.error("AudioRecorder: engine recovery failed: \(error.localizedDescription)")
                }
            }
        }
    }

    private func cleanupTmp(url: URL?) {
        guard let url else { return }
        lock.lock(); _outputURL = nil; lock.unlock()
        try? FileManager.default.removeItem(at: url)
    }

    private static func computeRMS(samples: UnsafePointer<Int16>, count: Int) -> Float {
        guard count > 0 else { return 0 }
        var sum: Float = 0
        for i in 0..<count {
            let s = Float(samples[i]) / Float(Int16.max)
            sum += s * s
        }
        return sqrt(sum / Float(count))
    }
}

// MARK: - Supporting types

struct RecordingResult {
    let audioData: Data
    let duration: TimeInterval
    let hasSpeech: Bool
}

enum AudioRecorderError: LocalizedError {
    case formatUnavailable
    case converterUnavailable

    var errorDescription: String? {
        let locale = LocalizationManager.currentLocale
        switch self {
        case .formatUnavailable:
            return String(localized: "Не удалось создать аудиоформат для записи", locale: locale)
        case .converterUnavailable:
            return String(localized: "Не удалось инициализировать аудио-конвертер", locale: locale)
        }
    }
}
