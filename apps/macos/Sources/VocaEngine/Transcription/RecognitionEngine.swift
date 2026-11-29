import AudioCommon
@preconcurrency import ParakeetASR
@preconcurrency import Qwen3ASR
import Foundation
import os

actor RecognitionEngine {
    private var model: (any SpeechRecognitionModel)?
    /// Модель со своим инференсом живёт отдельным полем: общего протокола
    /// с моделями speech-swift у неё нет, а вычисления обе ведут здесь.
    private var ownRuntime: GigaAMV4Recognizer?
    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "Recognizer")

    /// `offline` грузит модель speech-swift из кэша без запроса к HuggingFace,
    /// его передают, когда все файлы манифеста уже на диске.
    func load(_ candidate: RecognitionModel, offline: Bool, progress: @escaping @Sendable (Double) -> Void) async throws {
        switch candidate {
        case .parakeetV3:
            model = try await ParakeetASRModel.fromPretrained(
                modelId: candidate.modelId,
                offlineMode: offline,
                progressHandler: { fraction, _ in progress(fraction) }
            )
        case .qwen06b:
            model = try await Qwen3ASRModel.fromPretrained(
                modelId: candidate.modelId,
                offlineMode: offline,
                progressHandler: { fraction, _ in progress(fraction) }
            )
        case .gigaamV4:
            progress(1)
            let started = CFAbsoluteTimeGetCurrent()
            ownRuntime = try GigaAMV4Recognizer(modelDirectory: GigaAMInstall.modelDirectory)
            let elapsed = CFAbsoluteTimeGetCurrent() - started
            logger.notice("gigaamV4 поднята за \(elapsed, format: .fixed(precision: 2))s")
        }
    }

    func unload() {
        if let manageable = model as? ModelMemoryManageable, manageable.isLoaded { manageable.unload() }
        model = nil
        ownRuntime = nil
    }

    func transcribe(
        audioData: Data,
        model candidate: RecognitionModel,
        language: RecognitionLanguage,
        terms: String,
        leadingTrimSeconds: TimeInterval = 0
    ) async throws -> String {
        if let ownRuntime {
            return try transcribeWithOwnRuntime(
                ownRuntime,
                audioData: audioData,
                candidate: candidate,
                leadingTrimSeconds: leadingTrimSeconds)
        }
        guard let recognizer = model else { throw TranscriptionError.localModelUnavailable("Модель выгружена") }
        var samples = try Self.decodeSamples(from: audioData, targetSampleRate: recognizer.inputSampleRate)

        // Отрезаем начало под стартовым сигналом: микрофон открывается раньше,
        // чем сигнал доигрывает, иначе человек ждёт треть секунды до записи.
        let trim = Int(leadingTrimSeconds * Double(recognizer.inputSampleRate))
        if trim > 0, trim < samples.count {
            samples.removeFirst(trim)
        }

        guard !samples.isEmpty else { throw TranscriptionError.silentRecording }

        let started = CFAbsoluteTimeGetCurrent()
        let steering = candidate.languageSteering(for: language)
        let text: String
        // Общий протокол контекста не знает, а он решает пунктуацию и
        // сохранение латиницы, поэтому у Qwen вызывается его собственный вход.
        if let qwen = recognizer as? Qwen3ASRModel {
            let options = RecognitionDefaults.qwenOptions(
                language: steering,
                context: candidate.contextPrompt(terms: terms))
            text = qwen.transcribe(
                audio: samples,
                sampleRate: recognizer.inputSampleRate,
                options: options
            )
        } else {
            text = recognizer.transcribe(
                audio: samples,
                sampleRate: recognizer.inputSampleRate,
                language: steering
            )
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - started
        let duration = Double(samples.count) / Double(recognizer.inputSampleRate)
        // notice, а не info: info в журнал не сохраняется, а эти числа нужны,
        // чтобы сравнивать модели по фактическим прогонам, а не по обещаниям.
        let rtf = duration > 0 ? elapsed / duration : 0
        logger.notice("\(candidate.diagnosticName, privacy: .public): \(elapsed, format: .fixed(precision: 2))s на \(duration, format: .fixed(precision: 2))s речи, RTF \(rtf, format: .fixed(precision: 3))")

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TranscriptionError.silentRecording }

        // Страховка от повтора подсказки. Модель иногда выдаёт подсказку
        // вместо расшифровки, и отдать её в чужое поле ввода хуже, чем
        // сказать, что речи не слышно.
        if let context = candidate.contextPrompt(terms: terms),
           Self.looksLikeEcho(of: context, in: trimmed) {
            logger.error("Model echoed the context hint instead of transcribing")
            throw TranscriptionError.silentRecording
        }
        return text
    }

    /// Путь модели со своим инференсом. Отличается от общего тем, что звук
    /// приводится к частоте самой модели и подсказок она не принимает.
    private func transcribeWithOwnRuntime(
        _ recognizer: GigaAMV4Recognizer,
        audioData: Data,
        candidate: RecognitionModel,
        leadingTrimSeconds: TimeInterval
    ) throws -> String {
        var samples = try Self.decodeSamples(from: audioData, targetSampleRate: AudioFormat.sampleRate)
        let trim = Int(leadingTrimSeconds * Double(AudioFormat.sampleRate))
        if trim > 0, trim < samples.count { samples.removeFirst(trim) }
        guard !samples.isEmpty else { throw TranscriptionError.silentRecording }

        let started = CFAbsoluteTimeGetCurrent()
        let text: String
        do {
            text = try recognizer.transcribe(samples: samples, sampleRate: AudioFormat.sampleRate)
        } catch {
            throw TranscriptionError.localModelUnavailable(error.localizedDescription)
        }
        let elapsed = CFAbsoluteTimeGetCurrent() - started
        let duration = Double(samples.count) / Double(AudioFormat.sampleRate)
        let rtf = duration > 0 ? elapsed / duration : 0
        logger.notice("\(candidate.diagnosticName, privacy: .public): \(elapsed, format: .fixed(precision: 2))s на \(duration, format: .fixed(precision: 2))s речи, RTF \(rtf, format: .fixed(precision: 3))")

        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw TranscriptionError.silentRecording }
        return trimmed
    }

    private static func looksLikeEcho(of context: String, in text: String) -> Bool {
        let hintWords = Set(context.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }))
        guard hintWords.count >= 3 else { return false }
        let textWords = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard textWords.count >= 3 else { return false }
        let overlap = textWords.filter { hintWords.contains($0) }.count
        return Double(overlap) / Double(textWords.count) > 0.8
    }

    private nonisolated static func decodeSamples(from data: Data, targetSampleRate: Int) throws -> [Float] {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("voca-decode-\(UUID().uuidString)")
            .appendingPathExtension("wav")
        // Файл сразу создаётся с правами владельца: в нём речь, а обычная
        // запись с umask успела бы полежать с 644 и после неудачного chmod
        // осталась бы такой. Атомарная запись здесь не годится: она создаёт
        // новый файл с umask и снова открывает окно.
        guard FileManager.default.createFile(
            atPath: url.path,
            contents: nil,
            attributes: [.posixPermissions: 0o600]
        ) else {
            throw TranscriptionError.localModelUnavailable("не удалось создать временный файл для декодирования")
        }
        defer { try? FileManager.default.removeItem(at: url) }
        try data.write(to: url)
        return try AudioFileLoader.load(url: url, targetSampleRate: targetSampleRate)
    }
}
