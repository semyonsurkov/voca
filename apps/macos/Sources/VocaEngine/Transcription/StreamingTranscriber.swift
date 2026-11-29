import AVFoundation
import AudioCommon
import Combine
import Foundation
import NemotronStreamingASR
import OSLog

/// Experimental live streaming transcription (offline, Russian).
///
/// Unlike `SpeechRecognizer` (batch: whole clip → text on stop), this feeds
/// the microphone to a streaming model in real time and emits a growing
/// partial transcript as the user speaks. Used to
/// evaluate live dictation before wiring text insertion into the focused field.
@MainActor
final class StreamingTranscriber: ObservableObject {
    enum State: Equatable {
        case notDownloaded
        case downloading
        case preparing
        case ready
        case failed(String)
    }

    static let shared = StreamingTranscriber()

    @Published private(set) var state: State = .notDownloaded
    @Published private(set) var gigaamState: State = .notDownloaded
    /// Latest partial transcript for the in-progress utterance.
    @Published private(set) var partial: String = ""

    /// Called on the main actor with each partial transcript update — the
    /// driver types the delta into the focused field.
    var onPartial: (@MainActor @Sendable (String) -> Void)?
    /// Mic level for the flow-bar waveform, updated as buffers are consumed.
    @Published private(set) var rmsLevel: Float = 0

    /// Rate every model in this pipeline expects; also the rate `captured`
    /// samples are in, so durations derive from it.
    static let sampleRate = AudioFormat.sampleRate

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "Streaming")
    // "auto" (not "ru-RU"): a hard language lock garbles English words spoken
    // inside Russian speech. Auto resolves to the same full multilingual ship,
    // so this costs no extra download.
    private let language = "auto"
    private let chunkMs = 1120

    private var model: NemotronStreamingASRMLXModel?
    private var session: StreamingRecognitionEngine?
    private let gigaamEngine = StreamingRecognitionEngine()
    private var gigaamLoadingTask: Task<Void, Never>?
    private var gigaamCleanup: Task<Void, Never>?
    private var isGigaAMSession = false
    private var gigaamSpeech = SpeechDetector()
    private var gigaamSpeechDetected = false
    private var gigaamInferenceFailed = false
    /// Закреплённые сегменты текущей сессии, ключ это индекс сегмента.
    private var segments: [Int: String] = [:]
    /// Сегменты, которые модель ещё пересматривает.
    private var pending: [Int: String] = [:]
    /// Префикс provisional-текста, подтверждённый двумя обновлениями подряд.
    private var stablePrefix = StableTranscriptPrefix()
    /// Расхождение сумм на время работы процесса. Без него каждая диктовка
    /// видела бы неготовую модель, молча запускала повторную загрузку 630 МБ,
    /// получала то же расхождение и снова удаляла каталог.
    private var integrityRejected = false
    private var loadingTask: Task<Void, Never>?
    private var capture: MicCapture?
    private var feedContinuation: AsyncStream<[Float]>.Continuation?
    private var consumerTask: Task<Void, Never>?
    private var captureID: UUID?

    /// 16 kHz mono samples captured this session — reused for a batch
    /// correction pass so the final inserted text is high-accuracy.
    private var captured: [Float] = []
    /// Окно захвата, занятое тоном старта: смещение в сэмплах и длина.
    /// Тон звучит, когда микрофон уже пишет, поэтому он попадает в запись, и
    /// вырезать его надо именно с этой позиции. Обрезка от начала снимала бы
    /// первые слова и оставляла тон на месте.
    private var chimeWindow: (offset: Int, length: Int)?

    private init() {
        state = modelsAreCached ? .preparing : .notDownloaded
        gigaamState = gigaamIsCached ? .preparing : .notDownloaded
    }

    // MARK: - Model lifecycle

    static let gigaamSizeBytes: Int64 = 915 * 1024 * 1024

    var gigaamIsCached: Bool {
        ModelIntegrity.isComplete(ModelIntegrity.GigaAMStreamingModel(), in: GigaAMInstall.streamingDirectory)
    }

    func prepareGigaAM(allowDownload: Bool = false) async {
        if let gigaamLoadingTask {
            await gigaamLoadingTask.value
            return
        }
        guard gigaamState != .ready else { return }
        if case .failed = gigaamState, !allowDownload { return }
        let cached = gigaamIsCached
        guard cached || allowDownload else {
            gigaamState = .notDownloaded
            return
        }
        gigaamState = allowDownload ? .downloading : .preparing
        let task = Task { @MainActor in
            do {
                let package = ModelIntegrity.GigaAMStreamingModel()
                let directory = GigaAMInstall.streamingDirectory
                if case .manifestUnavailable(let reason) = ModelIntegrity.manifestAvailability(for: package) {
                    throw TranscriptionError.modelManifestUnavailable(reason)
                }
                if !cached || allowDownload { try await GigaAMInstall.downloadStreaming() }
                gigaamState = .preparing
                let integrity = await Task.detached(priority: .utility) {
                    ModelIntegrity.verify(package, modelDirectory: directory)
                }.value
                switch integrity {
                case .verified: break
                case .mismatch:
                    throw TranscriptionError.localModelUnavailable(
                        "Файлы потоковой модели не совпали с контрольными суммами: \(integrity.failureDescription ?? "")"
                    )
                case .unexpectedFiles:
                    throw TranscriptionError.modelHasUnexpectedFiles(integrity.failureDescription ?? "")
                case .manifestUnavailable(let reason):
                    throw TranscriptionError.modelManifestUnavailable(reason)
                }
                try await gigaamEngine.prepareGigaAM(in: directory)
                gigaamState = .ready
            } catch {
                logger.error("GigaAM streaming prepare failed: \(error.localizedDescription)")
                gigaamState = .failed(error.localizedDescription)
            }
        }
        gigaamLoadingTask = task
        await task.value
        gigaamLoadingTask = nil
    }

    /// Снимает запрет, поставленный расхождением контрольных сумм, и грузит
    /// модель заново. Вызывается кнопкой в настройках: без явной просьбы
    /// человека повторная загрузка не начинается.
    func reloadAfterIntegrityFailure() async {
        integrityRejected = false
        model = nil
        session = nil
        state = .notDownloaded
        await prepare(allowDownload: true)
    }

    /// Поднимает потоковую модель в память.
    /// `allowDownload` ставит только явное действие человека: включение
    /// живого ввода с подтверждением объёма или повторная загрузка после
    /// ошибки целостности. При запуске и во время диктовки нескачанная модель
    /// остаётся нескачанной, иначе без сети каждая диктовка заново уходила бы
    /// в фоновую загрузку.
    func prepare(allowDownload: Bool = false) async {
        guard model == nil, !integrityRejected else { return }
        // Launch warm-up and the settings toggle can both land here; without
        // this the model would be downloaded and loaded twice.
        if let loadingTask {
            await loadingTask.value
            return
        }
        guard allowDownload || modelsAreCached else {
            state = .notDownloaded
            return
        }
        let task = Task<Void, Never> { @MainActor [weak self] in
            await self?.load()
        }
        loadingTask = task
        await task.value
        loadingTask = nil
    }

    /// Квантование потоковой модели. Пятибитная берётся по той же причине,
    /// что и у Qwen: точнее восьмибитной при меньшем размере.
    private static let variant = NemotronMLXVariant.int5

    /// Ориентировочный размер на диске для подтверждения загрузки.
    static let approximateSizeBytes: Int64 = 540 * 1024 * 1024

    private func load() async {
        do {
            // Пригодность манифеста выясняется до загрузки: через потоковую
            // модель идёт та же речь, что и через пакетную, поэтому она
            // проверяется тем же способом.
            if case .manifestUnavailable(let reason) = ModelIntegrity.manifestAvailability(for: ModelIntegrity.StreamingModel()) {
                throw TranscriptionError.modelManifestUnavailable(reason)
            }

            let cached = modelsAreCached
            state = cached ? .preparing : .downloading
            let loaded = try await NemotronStreamingASRMLXModel.fromPretrained(
                variant: Self.variant,
                offlineMode: cached,
                progressHandler: { @Sendable _, _ in }
            )
            state = .preparing

            if let failure = await verifyIntegrity(of: Self.modelDirectory) { throw failure }

            model = loaded
            state = .ready
            logger.info("Streaming model ready (\(self.language) @ \(self.chunkMs)ms)")
        } catch {
            logger.error("Streaming prepare failed: \(error.localizedDescription)")
            state = .failed(error.localizedDescription)
        }
    }

    /// Возвращает ошибку целостности или nil. При расхождении сумм каталог
    /// модели удаляется: работать файлами неизвестного происхождения нельзя.
    private func verifyIntegrity(of directory: URL) async -> TranscriptionError? {
        let outcome = await Task.detached(priority: .utility) {
            ModelIntegrity.verify(ModelIntegrity.StreamingModel(), modelDirectory: directory)
        }.value

        switch outcome {
        case .verified:
            return nil
        case .mismatch:
            let description = outcome.failureDescription ?? "неизвестные файлы"
            integrityRejected = true
            // Полгигабайта файлов на главном акторе подвешивают интерфейс
            // целиком, и это уже наблюдали на удалении модели.
            let removalError = await Task.detached(priority: .utility) { () -> String? in
                do {
                    try FileManager.default.removeItem(at: directory)
                    return nil
                } catch {
                    return error.localizedDescription
                }
            }.value
            if let removalError {
                logger.error("Failed to delete streaming model: \(removalError)")
            }
            return .modelIntegrityFailed(description)
        case .unexpectedFiles:
            return .modelHasUnexpectedFiles(outcome.failureDescription ?? "неизвестные файлы")
        case .manifestUnavailable(let reason):
            return .modelManifestUnavailable(reason)
        }
    }

    // MARK: - Live session

    /// Start capturing the mic and feeding the streaming model. Partial
    /// transcripts land in `partial` as they arrive.
    /// - Parameter onCaptureLive: вызывается, когда микрофон отдал первый звук,
    ///   и возвращает длительность сыгранного тона. Тон играется отсюда, а не
    ///   раньше: на Bluetooth-гарнитуре открытие микрофона переводит устройство
    ///   в гарнитурный режим и обрывает воспроизведение, поэтому тон, сыгранный
    ///   до этого, не слышно. Занятое им окно вырезается из захвата здесь же.
    func startSession(
        microphoneUID: String?,
        useGigaAM: Bool = false,
        onCaptureLive: (@MainActor @Sendable () -> TimeInterval)? = nil
    ) async throws {
        let liveSession: StreamingRecognitionEngine
        if useGigaAM {
            guard gigaamState == .ready else { throw StreamingError.notReady }
            await gigaamCleanup?.value
            gigaamCleanup = nil
            liveSession = gigaamEngine
            gigaamSpeech = SpeechDetector()
            gigaamSpeechDetected = false
            gigaamInferenceFailed = false
        } else {
            if model == nil { await prepare() }
            guard let model else { throw StreamingError.notReady }
            liveSession = StreamingRecognitionEngine()
            try await liveSession.start(model: model, language: language)
        }

        let captureID = UUID()
        self.captureID = captureID
        session = liveSession
        isGigaAMSession = useGigaAM
        partial = ""
        segments = [:]
        pending = [:]
        stablePrefix = StableTranscriptPrefix()
        captured = []
        chimeWindow = nil

        // Ordered feed: the audio-thread tap yields resampled 16 kHz samples
        // into a stream; a single consumer drains it so the actor never sees
        // reordered chunks. The consumer also accumulates the samples for the
        // batch correction pass.
        let (stream, continuation) = AsyncStream<[Float]>.makeStream()
        feedContinuation = continuation
        consumerTask = Task { [weak self] in
            for await samples in stream {
                guard let self, !Task.isCancelled, self.captureID == captureID else { return }
                captured.append(contentsOf: samples)
                if let level = Self.rms(of: samples) { rmsLevel = level }

                if useGigaAM {
                    gigaamSpeech.feed(samples: samples, sampleRate: Self.sampleRate)
                    gigaamSpeechDetected = gigaamSpeechDetected || gigaamSpeech.hasSpeech
                    guard !gigaamInferenceFailed else { continue }
                    do {
                        let text = try await liveSession.pushGigaAM(samples)
                        guard !Task.isCancelled, self.captureID == captureID else { return }
                        if gigaamSpeechDetected {
                            partial = text
                            if let stable = stablePrefix.update(with: text) { onPartial?(stable) }
                        }
                    } catch {
                        guard self.captureID == captureID else { return }
                        gigaamInferenceFailed = true
                        logger.error("GigaAM streaming inference failed: \(error.localizedDescription)")
                    }
                    continue
                }

                let chunk = CapturedAudioChunk(
                    samples: samples,
                    sampleRate: Self.sampleRate,
                    hostTime: nil
                )
                guard let updates = try? await liveSession.push(chunk) else { continue }
                guard !Task.isCancelled else { return }
                apply(updates)
            }
        }

        // Захват живёт отдельным типом: он же переживает смену аудиоустройства,
        // из-за которой сессия раньше молча получала ноль сэмплов.
        // continuation это значение, захваченное сильно; оно закрывается в
        // finishSession()/cancelSession() вместе с остановкой захвата.
        let capture = MicCapture(
            targetSampleRate: Self.sampleRate,
            microphoneUID: microphoneUID
        ) { @Sendable samples in
            continuation.yield(samples)
        }
        do {
            try await capture.start()
        } catch {
            cancelSession()
            throw error
        }
        self.capture = capture
    }

    /// Stop the mic, flush remaining audio, and return the streaming transcript
    /// plus the captured 16 kHz samples (for a batch correction pass).
    func finishSession() async -> (streamingText: String, samples: [Float], usedGigaAM: Bool, gigaamFailed: Bool) {
        let usedGigaAM = isGigaAMSession
        let diagnostics = await capture?.stopAndDrain()
        capture = nil

        feedContinuation?.finish()
        feedContinuation = nil
        await consumerTask?.value
        consumerTask = nil

        var gigaamFailed = usedGigaAM && gigaamInferenceFailed
        if usedGigaAM, let liveSession = session {
            if gigaamFailed {
                await liveSession.resetGigaAM()
            } else {
                do {
                    let text = try await liveSession.finishGigaAM()
                    if gigaamSpeechDetected { partial = text }
                } catch {
                    gigaamFailed = true
                    logger.error("GigaAM streaming flush failed: \(error.localizedDescription)")
                }
            }
        } else if let liveSession = session, let updates = try? await liveSession.finish() {
            apply(updates)
        }
        // Хвост, который модель так и не закрепила, дописывается в поле: иначе
        // последние слова останутся только в панели.
        if !pending.isEmpty {
            let full = [joined(segments), joined(pending)].filter { !$0.isEmpty }.joined(separator: " ")
            pending = [:]
            onPartial?(full)
            partial = full
        }
        session = nil
        isGigaAMSession = false
        let final = partial
        let samples = withoutChime(captured)
        captured = []
        chimeWindow = nil
        rmsLevel = 0
        let peak = samples.reduce(Float(0)) { max($0, abs($1)) }
        logger.notice("Capture level: peak \(peak, format: .fixed(precision: 4))")
        if let diagnostics {
            logger.notice(
                """
                Live session done: \(final.count) chars, \(samples.count) samples, \
                \(diagnostics.buffers) buffers, \(diagnostics.restarts) device restarts, \
                \(diagnostics.droppedBuffers) dropped buffers
                """
            )
            if let failure = diagnostics.lastError {
                logger.error("Capture reported: \(failure)")
            }
        }
        return (final, samples, usedGigaAM, gigaamFailed)
    }

    /// Убирает из захвата отрезок, занятый тоном старта.
    private func withoutChime(_ samples: [Float]) -> [Float] {
        guard let window = chimeWindow, window.length > 0, window.offset < samples.count else {
            return samples
        }
        var trimmed = samples
        let end = min(window.offset + window.length, trimmed.count)
        trimmed.removeSubrange(window.offset..<end)
        return trimmed
    }

    /// Разделяет закреплённый текст и неустойчивый хвост.
    ///
    /// В поле ввода попадает только префикс, который не изменился между двумя
    /// соседними обновлениями. Остальной хвост модель вправе пересмотреть.
    private func apply(_ updates: [StreamingRecognitionUpdate]) {
        for update in updates where !update.text.isEmpty {
            if update.isFinal {
                if segments[update.segmentIndex] != update.text {
                    segments[update.segmentIndex] = update.text
                }
                pending.removeValue(forKey: update.segmentIndex)
            } else {
                pending[update.segmentIndex] = update.text
            }
        }

        let committed = joined(segments)
        let tail = joined(pending)
        partial = [committed, tail].filter { !$0.isEmpty }.joined(separator: " ")

        if let stable = stablePrefix.update(with: partial) { onPartial?(stable) }
    }

    private func joined(_ parts: [Int: String]) -> String {
        parts.keys.sorted().compactMap { parts[$0] }.joined(separator: " ")
    }

    private static func rms(of samples: [Float]) -> Float? {
        guard !samples.isEmpty else { return nil }
        var sum: Float = 0
        for sample in samples { sum += sample * sample }
        return (sum / Float(samples.count)).squareRoot()
    }

    /// Build a 16 kHz mono 16-bit WAV from captured samples, for feeding the
    /// batch transcriber (which expects WAV `Data`).
    /// Abort the session without producing a transcript.
    func cancelSession() {
        captureID = nil
        _ = capture?.stop()
        capture = nil
        feedContinuation?.finish()
        feedContinuation = nil
        consumerTask?.cancel()
        consumerTask = nil
        rmsLevel = 0
        captured = []
        chimeWindow = nil
        partial = ""
        stablePrefix = StableTranscriptPrefix()
        if isGigaAMSession, let session {
            gigaamCleanup = Task { await session.resetGigaAM() }
        }
        isGigaAMSession = false
        session = nil
    }

    // MARK: - Cache

    private static var modelDirectory: URL {
        (try? HuggingFaceDownloader.getCacheDirectory(for: variant.modelId))
            ?? FileManager.default.temporaryDirectory
    }

    private var modelFolderURL: URL { Self.modelDirectory }

    /// Все файлы манифеста на диске. Без них модель поднимается только с
    /// разрешением на загрузку, и включение живого ввода спрашивает объём.
    var modelsAreCached: Bool {
        ModelIntegrity.isComplete(ModelIntegrity.StreamingModel(), in: modelFolderURL)
    }

    enum StreamingError: Error { case notReady }
}
