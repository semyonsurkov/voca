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
    /// Latest partial transcript for the in-progress utterance.
    @Published private(set) var partial: String = ""

    /// Called on the main actor with each partial transcript update — the
    /// driver types the delta into the focused field.
    var onPartial: (@MainActor @Sendable (String) -> Void)?
    /// Mic level for the flow-bar waveform, updated as buffers are consumed.
    @Published private(set) var rmsLevel: Float = 0

    /// Rate every model in this pipeline expects; also the rate `captured`
    /// samples are in, so durations derive from it.
    static let sampleRate = 16000
    private static let tapBufferSize: AVAudioFrameCount = 4096

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "Streaming")
    // "auto" (not "ru-RU"): a hard language lock garbles English words spoken
    // inside Russian speech. Auto resolves to the same full multilingual ship,
    // so this costs no extra download.
    private let language = "auto"
    private let chunkMs = 1120

    private var model: NemotronStreamingASRMLXModel?
    private var session: (any StreamingRecognitionSession)?
    /// Закреплённые сегменты текущей сессии, ключ это индекс сегмента.
    private var segments: [Int: String] = [:]
    /// Сегменты, которые модель ещё пересматривает.
    private var pending: [Int: String] = [:]
    /// Расхождение сумм на время работы процесса. Без него каждая диктовка
    /// видела бы неготовую модель, молча запускала повторную загрузку 630 МБ,
    /// получала то же расхождение и снова удаляла каталог.
    private var integrityRejected = false
    private var loadingTask: Task<Void, Never>?
    private var engine: AVAudioEngine?
    private var feedContinuation: AsyncStream<[Float]>.Continuation?
    private var consumerTask: Task<Void, Never>?

    /// 16 kHz mono samples captured this session — reused for a batch
    /// correction pass so the final inserted text is high-accuracy.
    private var captured: [Float] = []

    private init() {
        state = modelsAreCached ? .preparing : .notDownloaded
    }

    // MARK: - Model lifecycle

    /// Download (if needed) and load the streaming model.
    /// Снимает запрет, поставленный расхождением контрольных сумм, и грузит
    /// модель заново. Вызывается кнопкой в настройках: без явной просьбы
    /// человека повторная загрузка не начинается.
    func reloadAfterIntegrityFailure() async {
        integrityRejected = false
        model = nil
        session = nil
        state = .notDownloaded
        await prepare()
    }

    func prepare() async {
        guard model == nil else { return }
        // Launch warm-up and the settings toggle can both land here; without
        // this the model would be downloaded and loaded twice.
        if let loadingTask {
            await loadingTask.value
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

    private func load() async {
        guard !integrityRejected else { return }
        do {
            // Пригодность манифеста выясняется до загрузки: через потоковую
            // модель идёт та же речь, что и через пакетную, поэтому она
            // проверяется тем же способом.
            if case .manifestUnavailable(let reason) = ModelIntegrity.manifestAvailability(for: ModelIntegrity.StreamingModel()) {
                throw TranscriptionError.modelManifestUnavailable(reason)
            }

            state = modelsAreCached ? .preparing : .downloading
            let loaded = try await NemotronStreamingASRMLXModel.fromPretrained(
                variant: Self.variant,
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
    func startSession() async throws {
        let loaded: NemotronStreamingASRMLXModel
        if let model {
            loaded = model
        } else {
            await prepare()
            guard let model else { throw StreamingError.notReady }
            loaded = model
        }

        let liveSession = try loaded.makeStreamingSession(language: language)
        session = liveSession
        partial = ""
        segments = [:]
        pending = [:]
        captured = []

        // Ordered feed: the audio-thread tap yields resampled 16 kHz samples
        // into a stream; a single consumer drains it so the actor never sees
        // reordered chunks. The consumer also accumulates the samples for the
        // batch correction pass.
        let (stream, continuation) = AsyncStream<[Float]>.makeStream()
        feedContinuation = continuation
        consumerTask = Task { [weak self] in
            for await samples in stream {
                guard let self else { return }
                captured.append(contentsOf: samples)
                if let level = Self.rms(of: samples) { rmsLevel = level }

                let chunk = CapturedAudioChunk(
                    samples: samples,
                    sampleRate: Self.sampleRate,
                    hostTime: nil
                )
                guard let updates = try? liveSession.push(chunk) else { continue }
                apply(updates)
            }
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        // The tap runs on a realtime audio thread, so the block must be
        // nonisolated: @Sendable strips the enclosing @MainActor isolation
        // that would otherwise trip a runtime executor assertion and crash.
        // continuation is a value type captured strongly; it is finished in
        // finishSession()/cancelSession() when the tap is removed.
        logger.notice("Mic input format: \(format.channelCount) ch @ \(format.sampleRate, format: .fixed(precision: 0)) Hz")
        guard let resampler = MicResampler(from: format, targetSampleRate: Self.sampleRate) else {
            logger.error("Mic resampler unavailable for input format, is microphone access granted?")
            throw StreamingError.notReady
        }
        input.installTap(onBus: 0, bufferSize: Self.tapBufferSize, format: format) { @Sendable buffer, _ in
            guard let samples = resampler.samples(from: buffer), !samples.isEmpty else { return }
            continuation.yield(samples)
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
        logger.notice("Live engine started, running \(engine.isRunning)")
    }

    /// Stop the mic, flush remaining audio, and return the streaming transcript
    /// plus the captured 16 kHz samples (for a batch correction pass).
    func finishSession() async -> (streamingText: String, samples: [Float]) {
        let wasRunning = engine?.isRunning ?? false
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil

        feedContinuation?.finish()
        feedContinuation = nil
        await consumerTask?.value
        consumerTask = nil

        if let liveSession = session, let updates = try? liveSession.finish() {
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
        let final = partial
        let samples = captured
        captured = []
        rmsLevel = 0
        logger.notice("Live session done: \(final.count) chars, \(samples.count) samples, engine was running \(wasRunning)")
        return (final, samples)
    }

    /// Разделяет закреплённый текст и неустойчивый хвост.
    ///
    /// В поле ввода печатается только закреплённое, то есть сегменты, которые
    /// модель пометила окончательными. Такой текст умеет только расти, и
    /// печать сводится к дописыванию хвоста: переписывать уже набранное не
    /// приходится, поэтому ничего не дёргается и не съедается.
    ///
    /// Неустойчивый хвост показывается в своей панели, где его правки никому
    /// не мешают.
    private func apply(_ updates: [StreamingRecognitionUpdate]) {
        var committedChanged = false
        for update in updates where !update.text.isEmpty {
            if update.isFinal {
                if segments[update.segmentIndex] != update.text {
                    segments[update.segmentIndex] = update.text
                    committedChanged = true
                }
                pending.removeValue(forKey: update.segmentIndex)
            } else {
                pending[update.segmentIndex] = update.text
            }
        }

        let committed = joined(segments)
        let tail = joined(pending)
        partial = [committed, tail].filter { !$0.isEmpty }.joined(separator: " ")

        // Наружу уходит весь текст, включая неустойчивый хвост: иначе при
        // модели, которая закрепляет сегменты только в конце записи, живая
        // печать не появлялась вовсе. Безопасность обеспечивает получатель,
        // он только дописывает и никогда не переписывает.
        _ = committedChanged
        onPartial?(partial)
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
    static func wavData(from samples: [Float], sampleRate: Int = StreamingTranscriber.sampleRate) -> Data {
        var pcm = [Int16]()
        pcm.reserveCapacity(samples.count)
        for s in samples { pcm.append(Int16(max(-1, min(1, s)) * 32767)) }
        let dataSize = pcm.count * 2

        var header = Data()
        header.reserveCapacity(44)
        func put32(_ v: UInt32) { var x = v.littleEndian; withUnsafeBytes(of: &x) { header.append(contentsOf: $0) } }
        func put16(_ v: UInt16) { var x = v.littleEndian; withUnsafeBytes(of: &x) { header.append(contentsOf: $0) } }
        header.append(Data("RIFF".utf8)); put32(UInt32(36 + dataSize))
        header.append(Data("WAVE".utf8))
        header.append(Data("fmt ".utf8)); put32(16); put16(1); put16(1)
        put32(UInt32(sampleRate)); put32(UInt32(sampleRate * 2)); put16(2); put16(16)
        header.append(Data("data".utf8)); put32(UInt32(dataSize))

        var out = header
        pcm.withUnsafeBytes { out.append(contentsOf: $0) }
        return out
    }

    /// Abort the session without producing a transcript.
    func cancelSession() {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil
        feedContinuation?.finish()
        feedContinuation = nil
        consumerTask?.cancel()
        consumerTask = nil
        rmsLevel = 0
        partial = ""
        session = nil
    }

    // MARK: - Cache

    private static var modelDirectory: URL {
        (try? HuggingFaceDownloader.getCacheDirectory(for: variant.modelId))
            ?? FileManager.default.temporaryDirectory
    }

    private var modelFolderURL: URL { Self.modelDirectory }

    private var modelsAreCached: Bool {
        FileManager.default.fileExists(atPath: modelFolderURL.appendingPathComponent("metadata.json").path)
    }

    enum StreamingError: Error { case notReady }
}
