import Combine
import FluidAudio
import Foundation
import OSLog

@MainActor
final class LocalParakeetTranscriber: ObservableObject {
    enum State: Equatable {
        case notDownloaded
        case downloading(Double)
        case preparing
        case ready
        case failed(String)
    }

    static let shared = LocalParakeetTranscriber()

    @Published private(set) var state: State = .notDownloaded
    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "LocalParakeet")
    private var manager: AsrManager?
    private var loadingTask: Task<Void, Never>?
    private var loadingError: String?
    private var integrityFailure: TranscriptionError?
    /// Расхождение сумм на время работы процесса: иначе каждая следующая
    /// диктовка заново выкачивала бы модель ради того же расхождения.
    private var integrityRejected = false

    private init() {
        refreshState()
    }

    func refreshState() {
        guard loadingTask == nil, manager == nil, !integrityRejected else { return }
        state = modelsAreCached ? .preparing : .notDownloaded
    }

    func prepare() async {
        do {
            _ = try await pipeline()
        } catch {
            logger.error("Parakeet preparation failed: \(error.localizedDescription)")
        }
    }

    /// Removes the cached Parakeet model from disk and resets to a clean
    /// not-downloaded state. Nils `manager` so `refreshState()` (which
    /// early-returns while a manager is loaded) works afterwards.
    func deleteModel() async {
        loadingTask?.cancel()
        loadingTask = nil
        manager = nil
        loadingError = nil
        state = .notDownloaded
        // Человек попросил заново, значит прежний вердикт больше не действует.
        // Ошибку тоже снимаем: оставленная, она выстрелила бы в конце уже
        // успешной загрузки.
        integrityRejected = false
        integrityFailure = nil

        // Half a gigabyte of files: removing it on the main actor freezes the
        // settings window, so the filesystem work happens off it.
        let folder = modelFolderURL
        let failure = await Task.detached(priority: .utility) { () -> String? in
            do {
                if FileManager.default.fileExists(atPath: folder.path) {
                    try FileManager.default.removeItem(at: folder)
                }
                return nil
            } catch {
                return error.localizedDescription
            }
        }.value

        if let failure {
            logger.error("Failed to delete Parakeet model: \(failure)")
        } else {
            logger.info("Parakeet model deleted")
        }
    }

    /// Actual on-disk size of the cached model, or nil if not present.
    /// Used to show a real size instead of a hard-coded estimate.
    nonisolated func installedSizeBytes() -> Int64? {
        guard modelsAreCached else { return nil }
        guard let enumerator = FileManager.default.enumerator(
            at: modelFolderURL,
            includingPropertiesForKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        ) else { return nil }

        var total: Int64 = 0
        for case let url as URL in enumerator {
            let values = try? url.resourceValues(forKeys: [.totalFileAllocatedSizeKey, .fileAllocatedSizeKey])
            total += Int64(values?.totalFileAllocatedSize ?? values?.fileAllocatedSize ?? 0)
        }
        return total
    }

    func transcribe(audioData: Data, language _: String?) async throws -> String {
        let manager: AsrManager
        do {
            manager = try await pipeline()
        } catch let error as TranscriptionError {
            // Свои ошибки пробрасываются как есть: обёртка давала текст вида
            // «Не удалось запустить локальное распознавание: Файлы модели не
            // совпали с контрольными суммами…».
            throw error
        } catch {
            throw TranscriptionError.localModelUnavailable(error.localizedDescription)
        }

        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("voca-parakeet-\(UUID().uuidString)")
            .appendingPathExtension("wav")
        do {
            try audioData.write(to: url, options: .atomic)
            defer { try? FileManager.default.removeItem(at: url) }
            var decoderState = TdtDecoderState.make()
            // No language hint on purpose: a hint turns on script-aware token
            // filtering, which drops non-Cyrillic candidates and mangles the
            // English words people mix into Russian dictation ("design tokens").
            let result = try await manager.transcribe(
                url,
                decoderState: &decoderState,
                language: nil
            )
            logger.info("Parakeet transcription: \(result.processingTime, format: .fixed(precision: 3))s, confidence=\(result.confidence)")
            guard !result.text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty else {
                throw TranscriptionError.silentRecording
            }
            return result.text
        } catch let error as TranscriptionError {
            throw error
        } catch {
            throw TranscriptionError.localModelUnavailable(error.localizedDescription)
        }
    }

    private func pipeline() async throws -> AsrManager {
        if let manager { return manager }
        if integrityRejected, let failure = integrityFailure {
            throw failure
        }
        if let loadingTask {
            await loadingTask.value
            if let manager { return manager }
            throw TranscriptionError.localModelUnavailable(loadingError ?? "ошибка загрузки Parakeet")
        }

        // Пригодность манифеста выясняется до загрузки: испорченная сборка
        // иначе выкачивала бы 461 МБ ради отказа в самом конце.
        if case .manifestUnavailable(let reason) = ModelIntegrity.manifestAvailability(for: RecognitionModel.parakeetV3) {
            let error = TranscriptionError.modelManifestUnavailable(reason)
            state = .failed(error.localizedDescription)
            throw error
        }

        loadingError = nil
        state = modelsAreCached ? .preparing : .downloading(0)
        let task = Task<Void, Never> { @MainActor [weak self] in
            guard let self else { return }
            do {
                let models = try await AsrModels.downloadAndLoad(version: .v3) { progress in
                    Task { @MainActor [weak self] in
                        guard let self else { return }
                        state = progress.fractionCompleted < 1
                            ? .downloading(progress.fractionCompleted)
                            : .preparing
                    }
                }
                // Целостность проверяется до первого использования модели:
                // и после загрузки из сети, и для файлов, принесённых руками.
                if let failure = await verifyIntegrity() {
                    integrityFailure = failure
                    return
                }
                let loadedManager = AsrManager(config: .default)
                try await loadedManager.loadModels(models)
                manager = loadedManager
            } catch {
                loadingError = error.localizedDescription
            }
        }
        loadingTask = task
        await task.value
        loadingTask = nil

        if let failure = integrityFailure {
            state = .failed(failure.localizedDescription)
            throw failure
        }

        guard let manager else {
            let message = loadingError ?? "ошибка загрузки Parakeet"
            state = .failed(message)
            throw TranscriptionError.localModelUnavailable(message)
        }
        state = .ready
        logger.info("Parakeet TDT v3 is ready")
        return manager
    }

    /// Возвращает описание отказа или nil, если всё сошлось.
    ///
    /// При расхождении сумм каталог модели удаляется: работать файлами
    /// неизвестного происхождения нельзя. Отсутствие манифеста каталог не
    /// трогает, потому что виновата сборка, а не модель.
    private func verifyIntegrity() async -> TranscriptionError? {
        let folder = modelFolderURL
        let outcome = await Task.detached(priority: .utility) {
            ModelIntegrity.verify(RecognitionModel.parakeetV3, modelDirectory: folder)
        }.value

        switch outcome {
        case .verified:
            return nil
        case .mismatch:
            let description = outcome.failureDescription ?? "неизвестные файлы"
            await deleteModel()
            integrityRejected = true
            return .modelIntegrityFailed(description)
        case .manifestUnavailable(let reason):
            return .modelManifestUnavailable(reason)
        }
    }

    private nonisolated var modelFolderURL: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("FluidAudio/Models/parakeet-tdt-0.6b-v3")
    }

    private nonisolated var modelsAreCached: Bool {
        FileManager.default.fileExists(atPath: modelFolderURL.appendingPathComponent("parakeet_vocab.json").path)
    }
}
