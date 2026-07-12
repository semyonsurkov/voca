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

    private init() {
        refreshState()
    }

    func refreshState() {
        guard loadingTask == nil, manager == nil else { return }
        state = modelsAreCached ? .preparing : .notDownloaded
    }

    func prepare() async {
        do {
            _ = try await pipeline()
        } catch {
            logger.error("Parakeet preparation failed: \(error.localizedDescription)")
        }
    }

    func transcribe(audioData: Data, language _: String?) async throws -> String {
        let manager: AsrManager
        do {
            manager = try await pipeline()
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
            let result = try await manager.transcribe(
                url,
                decoderState: &decoderState,
                language: .russian
            )
            logger.info("Parakeet transcription: \(result.processingTime, format: .fixed(precision: 3))s, confidence=\(result.confidence)")
            guard !result.text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines).isEmpty else {
                throw TranscriptionError.localModelUnavailable("модель вернула пустой результат")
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
        if let loadingTask {
            await loadingTask.value
            if let manager { return manager }
            throw TranscriptionError.localModelUnavailable(loadingError ?? "ошибка загрузки Parakeet")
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

        guard let manager else {
            let message = loadingError ?? "ошибка загрузки Parakeet"
            state = .failed(message)
            throw TranscriptionError.localModelUnavailable(message)
        }
        state = .ready
        logger.info("Parakeet TDT v3 is ready")
        return manager
    }

    private var modelsAreCached: Bool {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let folder = base.appendingPathComponent("FluidAudio/Models/parakeet-tdt-0.6b-v3")
        return FileManager.default.fileExists(atPath: folder.appendingPathComponent("parakeet_vocab.json").path)
    }
}
