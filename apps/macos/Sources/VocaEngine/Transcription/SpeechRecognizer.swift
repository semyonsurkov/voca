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
    private var model: RecognitionEngine?
    private var loadingTask: Task<Void, Never>?
    private var loadID: UUID?
    /// Модель, которая грузится прямо сейчас. Нужна, чтобы удаление отменяло
    /// только свою загрузку, а не любую идущую.
    private var loadingModel: RecognitionModel?
    private var loadingError: String?
    /// Расхождение сумм на время работы процесса: иначе каждая диктовка
    /// заново выкачивала бы модель ради того же расхождения.
    private var rejected: Set<RecognitionModel> = []
    private var integrityFailure: TranscriptionError?

    private init() {}

    // MARK: - Состояние на диске

    /// Каталог модели `HuggingFaceDownloader.getCacheDirectory` создаёт при
    /// любом обращении, поэтому установленность проверяется по файлам
    /// манифеста, а не по наличию каталога.
    nonisolated func isInstalled(_ candidate: RecognitionModel) -> Bool {
        guard let directory = try? cacheDirectory(for: candidate) else { return false }
        return ModelIntegrity.isComplete(candidate, in: directory)
    }

    nonisolated func installedSizeBytes(_ candidate: RecognitionModel) -> Int64? {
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
        // Модель со своим инференсом лежит не в кеше HuggingFace: её веса
        // приходят архивом, и каталогом распоряжается приложение. Остальное
        // (проверка установки, размер, удаление, сверка сумм) отсюда работает
        // одинаково для всех моделей.
        if candidate.usesOwnRuntime { return GigaAMInstall.modelDirectory }
        return try HuggingFaceDownloader.getCacheDirectory(for: candidate.modelId)
    }

    // MARK: - Загрузка

    /// Готовит модель к работе. Без явной просьбы человека загрузка не
    /// начинается заново после расхождения контрольных сумм.
    /// `allowDownload` ставит только явное действие человека, кнопка
    /// загрузки в настройках: при запуске и во время диктовки нескачанная
    /// модель сразу даёт ошибку, а не уходит в сеть, которой может не быть.
    func prepare(_ candidate: RecognitionModel, allowDownload: Bool = false) async {
        guard !rejected.contains(candidate) else { return }
        do {
            _ = try await pipeline(candidate, allowDownload: allowDownload)
        } catch {
            logger.error("Prepare failed for \(candidate.diagnosticName, privacy: .public): \(error.localizedDescription)")
        }
    }

    /// Готовит модель к работе и сообщает вызывающему, почему это не вышло.
    /// Нужен движку: `prepare` для интерфейса глотает ошибку в состояние, а
    /// безголовому процессу нужен код и текст отказа.
    func load(_ candidate: RecognitionModel) async throws {
        _ = try await pipeline(candidate)
    }

    /// Освобождает веса, оставляя каталог модели на диске. Движок вызывает
    /// это по простою, чтобы не держать сотни мегабайт без работы. Состояние
    /// не переписывается: для приложения выгруженная модель не равна
    /// отсутствующей, а `loadedModel` уже говорит правду.
    func unload() async {
        await unloadCurrent()
    }

    /// Снимает запрет, поставленный расхождением сумм, и грузит модель заново.
    func reloadAfterIntegrityFailure(_ candidate: RecognitionModel) async {
        rejected.remove(candidate)
        integrityFailure = nil
        if loadedModel == candidate { await unloadCurrent() }
        state = .notDownloaded
        await prepare(candidate, allowDownload: true)
    }

    /// Удаляет веса модели с диска.
    func delete(_ candidate: RecognitionModel) async {
        // Отменяется только загрузка удаляемой модели. Раньше сбрасывался любой
        // loadID, поэтому удаление одной модели рвало скачивание другой: её
        // задача видела чужой идентификатор, выбрасывала результат, а
        // ожидающая сторона получала отказ «не удалось загрузить модель».
        if loadingModel == candidate {
            loadID = nil
            loadingTask?.cancel()
            loadingTask = nil
            loadingModel = nil
        }
        if loadedModel == candidate {
            await unloadCurrent()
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
            logger.error("Failed to delete \(candidate.diagnosticName, privacy: .public): \(failure)")
        } else {
            logger.notice("Model deleted: \(candidate.diagnosticName, privacy: .public)")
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
        let engine = try await pipeline(candidate)
        return try await engine.transcribe(audioData: audioData, model: candidate, language: language, terms: terms, leadingTrimSeconds: leadingTrimSeconds)
    }

    // MARK: - Внутреннее

    /// Освобождает вес прежней модели до загрузки новой.
    ///
    /// Без этого две модели существовали бы в памяти одновременно, а это
    /// больше гигабайта на пике при переключении. Ссылки на объект мало:
    /// веса живут в буферах MLX и освобождаются только явным unload.
    private func unloadCurrent() async {
        let previous = model
        model = nil
        loadedModel = nil
        await previous?.unload()
    }

    private func pipeline(_ candidate: RecognitionModel, allowDownload: Bool = false) async throws -> RecognitionEngine {
        if let model, loadedModel == candidate { return model }
        // Сюда попадаем либо когда модели нет, либо когда выбрана другая.
        // Во втором случае прежнюю надо выгрузить до загрузки новой.
        if model != nil { await unloadCurrent() }
        if rejected.contains(candidate), let failure = integrityFailure { throw failure }

        // Пригодность манифеста выясняется до загрузки: испорченная сборка
        // иначе выкачивала бы сотни мегабайт ради отказа в конце.
        if case .manifestUnavailable(let reason) = ModelIntegrity.manifestAvailability(for: candidate) {
            let error = TranscriptionError.modelManifestUnavailable(reason)
            state = .failed(error.localizedDescription)
            throw error
        }

        // Диктовка не ждёт идущую загрузку нескачанной модели: без сети это
        // минуты на «Распознаю…», а загрузка сама покажет своё состояние.
        if !allowDownload, loadingTask != nil, !isInstalled(candidate) {
            throw TranscriptionError.modelNotDownloaded
        }

        if let loadingTask {
            await loadingTask.value
            if let model, loadedModel == candidate { return model }
            // Чужая загрузка успела поставить свою модель, пока мы ждали.
            // Без повторной выгрузки обе остались бы в памяти: проверка выше
            // отработала, когда model ещё была пуста.
            if model != nil { await unloadCurrent() }
        }

        let installed = isInstalled(candidate)
        guard installed || allowDownload else {
            state = .notDownloaded
            throw TranscriptionError.modelNotDownloaded
        }
        loadingError = nil
        state = installed ? .preparing : .downloading(0)

        let loadID = UUID()
        self.loadID = loadID
        self.loadingModel = candidate
        let task = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            do {
                let reportProgress: @Sendable (Double) -> Void = { fraction in
                    Task { @MainActor [weak self] in
                        guard let self, self.loadID == loadID else { return }
                        state = fraction < 1 ? .downloading(fraction) : .preparing
                    }
                }
                if candidate.usesOwnRuntime {
                    if !installed { try await GigaAMInstall.download(progress: reportProgress) }
                    guard self.loadID == loadID, !Task.isCancelled else { return }
                    if let failure = await verifyIntegrity(candidate) {
                        integrityFailure = failure
                        rejected.insert(candidate)
                        return
                    }
                    guard self.loadID == loadID, !Task.isCancelled else { return }
                }
                let loaded = try await Self.load(candidate, offline: installed, progress: reportProgress)
                guard self.loadID == loadID, !Task.isCancelled else {
                    await loaded.unload()
                    return
                }
                if !candidate.usesOwnRuntime, let failure = await verifyIntegrity(candidate) {
                    // Веса выгружаются, как и в соседних ветках отказа: при
                    // расхождении сумм каталог модели удаляется с диска, и без
                    // выгрузки освободить её память было бы уже нечем.
                    await loaded.unload()
                    integrityFailure = failure
                    rejected.insert(candidate)
                    return
                }
                guard self.loadID == loadID, !Task.isCancelled else {
                    await loaded.unload()
                    return
                }
                model = loaded
                loadedModel = candidate
            } catch {
                guard self.loadID == loadID else { return }
                loadingError = error.localizedDescription
            }
        }
        loadingTask = task
        await task.value
        if self.loadID == loadID {
            loadingTask = nil
            loadingModel = nil
        }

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
        logger.notice("Model ready: \(candidate.diagnosticName, privacy: .public)")
        return model
    }

    private static func load(
        _ candidate: RecognitionModel,
        offline: Bool,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws -> RecognitionEngine {
        let engine = RecognitionEngine()
        try await engine.load(candidate, offline: offline, progress: progress)
        return engine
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

}
