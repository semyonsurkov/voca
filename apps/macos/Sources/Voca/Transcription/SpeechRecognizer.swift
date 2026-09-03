import AudioCommon
import Foundation
import ParakeetASR
import Qwen3ASR
import os

/// Загрузка и запуск выбранной модели распознавания.
///
/// Модели за одним протоколом `SpeechRecognitionModel`, поэтому здесь нет
/// разветвления на каждую: различается только загрузчик, а распознавание
/// одинаковое. Заменяет прежнюю привязку к единственной модели.
@MainActor
final class SpeechRecognizer: ObservableObject {
    enum State: Equatable {
        case notDownloaded
        case downloading(Double)
        case preparing
        case ready
        case failed(String)
    }

    static let shared = SpeechRecognizer()

    @Published private(set) var state: State = .notDownloaded
    /// Какая модель сейчас загружена в память.
    @Published private(set) var loadedModel: RecognitionModel?

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "Recognizer")
    private var model: (any SpeechRecognitionModel)?
    private var loadingTask: Task<Void, Never>?
    private var loadingError: String?
    /// Расхождение сумм на время работы процесса: иначе каждая диктовка
    /// заново выкачивала бы модель ради того же расхождения.
    private var rejected: Set<RecognitionModel> = []
    private var integrityFailure: TranscriptionError?

    private init() {}

    // MARK: - Состояние на диске

    func isInstalled(_ candidate: RecognitionModel) -> Bool {
        guard let directory = try? cacheDirectory(for: candidate) else { return false }
        return FileManager.default.fileExists(atPath: directory.path)
    }

    func installedSizeBytes(_ candidate: RecognitionModel) -> Int64? {
        guard let directory = try? cacheDirectory(for: candidate),
              let enumerator = FileManager.default.enumerator(
                at: directory,
                includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
              ) else { return nil }
        var total: Int64 = 0
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
            total += Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        return total > 0 ? total : nil
    }

    nonisolated func cacheDirectory(for candidate: RecognitionModel) throws -> URL {
        try HuggingFaceDownloader.getCacheDirectory(for: candidate.modelId)
    }

    // MARK: - Загрузка

    /// Готовит модель к работе. Без явной просьбы человека загрузка не
    /// начинается заново после расхождения контрольных сумм.
    func prepare(_ candidate: RecognitionModel) async {
        guard !rejected.contains(candidate) else { return }
        do {
            _ = try await pipeline(candidate)
        } catch {
            logger.error("Prepare failed for \(candidate.rawValue, privacy: .public): \(error.localizedDescription)")
        }
    }

    /// Снимает запрет, поставленный расхождением сумм, и грузит модель заново.
    func reloadAfterIntegrityFailure(_ candidate: RecognitionModel) async {
        rejected.remove(candidate)
        integrityFailure = nil
        if loadedModel == candidate { unloadCurrent() }
        state = .notDownloaded
        await prepare(candidate)
    }

    /// Удаляет веса модели с диска.
    func delete(_ candidate: RecognitionModel) async {
        loadingTask?.cancel()
        loadingTask = nil
        if loadedModel == candidate {
            unloadCurrent()
            state = .notDownloaded
        }
        rejected.remove(candidate)
        integrityFailure = nil

        guard let directory = try? cacheDirectory(for: candidate) else { return }
        // Полгигабайта файлов на главном акторе подвешивают интерфейс целиком.
        let failure = await Task.detached(priority: .utility) { () -> String? in
            do {
                if FileManager.default.fileExists(atPath: directory.path) {
                    try FileManager.default.removeItem(at: directory)
                }
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value
        if let failure {
            logger.error("Failed to delete \(candidate.rawValue, privacy: .public): \(failure)")
        } else {
            logger.notice("Model deleted: \(candidate.rawValue, privacy: .public)")
        }
    }

    // MARK: - Распознавание

    /// Язык передаётся в том виде, который понимает конкретная модель:
    /// см. `RecognitionModel.languageSteering(for:)`.
    func transcribe(
        audioData: Data,
        model candidate: RecognitionModel,
        language: RecognitionLanguage,
        terms: String,
        leadingTrimSeconds: TimeInterval = 0
    ) async throws -> String {
        let recognizer = try await pipeline(candidate)
        var samples = try await Task.detached(priority: .userInitiated) { [rate = recognizer.inputSampleRate] in
            try Self.decodeSamples(from: audioData, targetSampleRate: rate)
        }.value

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
            // Ограничители повторов. По умолчанию оба выключены, и жадное
            // декодирование срывается в бесконечный слог: наблюдалось
            // «Ололололо…» на всю длину вывода. Библиотека включает защиту
            // сама только на записях длиннее пятнадцати секунд, а срыв бывает
            // и на коротких.
            var options = Qwen3DecodingOptions()
            options.language = steering
            options.context = candidate.contextPrompt(terms: terms)
            options.repetitionPenalty = 1.15
            options.noRepeatNgramSize = 3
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
        logger.notice("\(candidate.rawValue, privacy: .public): \(elapsed, format: .fixed(precision: 2))s на \(duration, format: .fixed(precision: 2))s речи, RTF \(rtf, format: .fixed(precision: 3))")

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

    // MARK: - Внутреннее

    /// Освобождает вес прежней модели до загрузки новой.
    ///
    /// Без этого две модели существовали бы в памяти одновременно, а это
    /// больше гигабайта на пике при переключении. Ссылки на объект мало:
    /// веса живут в буферах MLX и освобождаются только явным unload.
    private func unloadCurrent() {
        if let manageable = model as? ModelMemoryManageable, manageable.isLoaded {
            let name = loadedModel?.rawValue ?? "model"
            logger.notice("Unloading \(name, privacy: .public), \(manageable.memoryFootprint) bytes")
            manageable.unload()
        }
        model = nil
        loadedModel = nil
    }

    /// Считает расшифровку повтором подсказки, если она почти целиком из неё
    /// состоит: сравниваются слова, а не строки, потому что модель может
    /// переставить или обрезать хвост.
    private static func looksLikeEcho(of context: String, in text: String) -> Bool {
        let hintWords = Set(context.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber }))
        guard hintWords.count >= 3 else { return false }
        let textWords = text.lowercased().split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        guard textWords.count >= 3 else { return false }
        let overlap = textWords.filter { hintWords.contains($0) }.count
        return Double(overlap) / Double(textWords.count) > 0.8
    }

    private func pipeline(_ candidate: RecognitionModel) async throws -> any SpeechRecognitionModel {
        if let model, loadedModel == candidate { return model }
        // Сюда попадаем либо когда модели нет, либо когда выбрана другая.
        // Во втором случае прежнюю надо выгрузить до загрузки новой.
        if model != nil { unloadCurrent() }
        if rejected.contains(candidate), let failure = integrityFailure { throw failure }

        // Пригодность манифеста выясняется до загрузки: испорченная сборка
        // иначе выкачивала бы сотни мегабайт ради отказа в конце.
        if case .manifestUnavailable(let reason) = ModelIntegrity.manifestAvailability(for: candidate) {
            let error = TranscriptionError.modelManifestUnavailable(reason)
            state = .failed(error.localizedDescription)
            throw error
        }

        if let loadingTask {
            await loadingTask.value
            if let model, loadedModel == candidate { return model }
        }

        loadingError = nil
        state = isInstalled(candidate) ? .preparing : .downloading(0)

        let task = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            do {
                let loaded = try await Self.load(candidate) { fraction in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        state = fraction < 1 ? .downloading(fraction) : .preparing
                    }
                }
                if let failure = await verifyIntegrity(candidate) {
                    integrityFailure = failure
                    rejected.insert(candidate)
                    return
                }
                model = loaded
                loadedModel = candidate
            } catch {
                loadingError = error.localizedDescription
            }
        }
        loadingTask = task
        await task.value
        loadingTask = nil

        if let failure = integrityFailure, rejected.contains(candidate) {
            state = .failed(failure.localizedDescription)
            throw failure
        }
        guard let model, loadedModel == candidate else {
            let message = loadingError ?? "не удалось загрузить модель"
            state = .failed(message)
            throw TranscriptionError.localModelUnavailable(message)
        }
        state = .ready
        logger.notice("Model ready: \(candidate.rawValue, privacy: .public)")
        return model
    }

    private static func load(
        _ candidate: RecognitionModel,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> any SpeechRecognitionModel {
        switch candidate {
        case .parakeetV3:
            return try await ParakeetASRModel.fromPretrained(
                modelId: candidate.modelId,
                progressHandler: { @Sendable fraction, _ in progress(fraction) }
            )
        case .qwen06b:
            return try await Qwen3ASRModel.fromPretrained(
                modelId: candidate.modelId,
                progressHandler: { @Sendable fraction, _ in progress(fraction) }
            )
        }
    }

    /// При расхождении сумм каталог модели удаляется: работать файлами
    /// неизвестного происхождения нельзя.
    private func verifyIntegrity(_ candidate: RecognitionModel) async -> TranscriptionError? {
        guard let directory = try? cacheDirectory(for: candidate) else { return nil }
        let outcome = await Task.detached(priority: .utility) {
            ModelIntegrity.verify(candidate, modelDirectory: directory)
        }.value

        switch outcome {
        case .verified:
            return nil
        case .mismatch:
            let description = outcome.failureDescription ?? "неизвестные файлы"
            await delete(candidate)
            return .modelIntegrityFailed(description)
        case .unexpectedFiles:
            // Модель не удаляется: её файлы целы, лишнее человек уберёт сам.
            return .modelHasUnexpectedFiles(outcome.failureDescription ?? "неизвестные файлы")
        case .manifestUnavailable(let reason):
            return .modelManifestUnavailable(reason)
        }
    }

    /// Запись приходит WAV-байтами от AVAudioRecorder, а моделям нужны
    /// сэмплы с их частотой, поэтому декодирование идёт через временный файл:
    /// AudioFileLoader умеет и пересчёт частоты.
    private nonisolated static func decodeSamples(from data: Data, targetSampleRate: Int) throws -> [Float] {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("voca-decode-\(UUID().uuidString)")
            .appendingPathExtension("wav")
        try data.write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }
        return try AudioFileLoader.load(url: url, targetSampleRate: targetSampleRate)
    }
}
