// Распознавание готового файла. Один путь для команды `transcribe` в пакетном
// режиме и в долгоживущем процессе: иначе проверка записи из терминала и
// работа плагина расходились бы в отсеве тишины.

import AudioCommon
import Foundation

struct EngineTranscript {
    let text: String
    let empty: Bool
    /// Сколько миллисекунд заняло распознавание, без чтения файла и проверки
    /// сумм: эту цифру клиент показывает как время работы модели.
    let durationMs: Int?
}

@MainActor
enum FileTranscriber {
    /// `ensureModel` вызывается после отсева тишины и до старта таймера:
    /// загрузка модели и проверка сумм не должны попадать в `durationMs` и не
    /// должны выполняться ради записи, где речи нет.
    static func transcribe(
        file: URL,
        model: RecognitionModel,
        language: RecognitionLanguage,
        ensureModel: (@MainActor () async throws -> Void)? = nil
    ) async throws -> EngineTranscript {
        guard FileManager.default.fileExists(atPath: file.path) else {
            throw EngineFailure.fileNotFound(file.path)
        }

        let samples: [Float]
        do {
            samples = try AudioFileLoader.load(url: file, targetSampleRate: AudioFormat.sampleRate)
        } catch {
            throw EngineFailure(
                code: "invalid_audio",
                message: "не удалось прочитать \(file.path): \(error.localizedDescription)",
                exitCode: EngineExitCode.failure)
        }

        // Тишина отсеивается до модели: на ней пакетная модель выдаёт
        // правдоподобную выдуманную фразу, и отдать её вызывающему хуже, чем
        // сказать, что речи не было.
        let detector = SpeechDetector()
        detector.feed(samples: samples, sampleRate: AudioFormat.sampleRate)
        guard detector.hasSpeech else {
            return EngineTranscript(text: "", empty: true, durationMs: nil)
        }

        if let ensureModel { try await ensureModel() }

        let data: Data
        do {
            data = try Data(contentsOf: file)
        } catch {
            throw EngineFailure(
                code: "invalid_audio",
                message: "не удалось прочитать \(file.path): \(error.localizedDescription)",
                exitCode: EngineExitCode.failure)
        }

        let recording = RecordingResult(
            audioData: data,
            duration: Double(samples.count) / Double(AudioFormat.sampleRate),
            hasSpeech: true)

        let started = CFAbsoluteTimeGetCurrent()
        do {
            let text = try await TranscriptionService.shared.transcribe(
                recording: recording,
                model: model,
                language: language,
                terms: "")
            let elapsed = CFAbsoluteTimeGetCurrent() - started
            return EngineTranscript(text: text, empty: false, durationMs: Int(elapsed * 1000))
        } catch let error as TranscriptionError where error == .silentRecording {
            return EngineTranscript(text: "", empty: true, durationMs: nil)
        } catch let error as TranscriptionError {
            throw EngineFailure.from(error, model: model)
        }
    }
}
