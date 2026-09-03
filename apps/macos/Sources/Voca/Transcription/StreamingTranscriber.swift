import AVFoundation
import Combine
import FluidAudio
import Foundation
import OSLog

/// Experimental live streaming transcription (offline, Russian).
///
/// Unlike `LocalParakeetTranscriber` (batch: whole clip → text on stop), this
/// feeds the microphone to FluidAudio's multilingual streaming model in real
/// time and emits a growing partial transcript as the user speaks. Used to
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

    private var manager: StreamingNemotronMultilingualAsrManager?
    /// Расхождение сумм на время работы процесса. Без него каждая диктовка
    /// видела бы неготовую модель, молча запускала повторную загрузку 630 МБ,
    /// получала то же расхождение и снова удаляла каталог.
    private var integrityRejected = false
    private var loadingTask: Task<Void, Never>?
    private var engine: AVAudioEngine?
    private var feedContinuation: AsyncStream<[Float]>.Continuation?
    private var consumerTask: Task<Void, Never>?
    private let converter = AudioConverter()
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
        manager = nil
        state = .notDownloaded
        await prepare()
    }

    func prepare() async {
        guard manager == nil else { return }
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
            let dir = try await StreamingNemotronMultilingualAsrManager.downloadVariant(
                languageCode: language, chunkMs: chunkMs
            )
            state = .preparing

            if let failure = await verifyIntegrity(of: dir) { throw failure }

            let mgr = StreamingNemotronMultilingualAsrManager()
            try await mgr.loadModels(from: dir)
            await mgr.setLanguage(language)
            manager = mgr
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
            // целиком, и это уже наблюдали в LocalParakeetTranscriber.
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
        case .manifestUnavailable(let reason):
            return .modelManifestUnavailable(reason)
        }
    }

    // MARK: - Live session

    /// Start capturing the mic and feeding the streaming model. Partial
    /// transcripts land in `partial` as they arrive.
    func startSession() async throws {
        let mgr: StreamingNemotronMultilingualAsrManager
        if let manager {
            mgr = manager
        } else {
            await prepare()
            guard let manager else { throw StreamingError.notReady }
            mgr = manager
        }

        await mgr.reset()
        partial = ""
        captured = []
        await mgr.setPartialCallback { [weak self] text in
            Task { @MainActor in
                self?.partial = text
                self?.onPartial?(text)
            }
        }

        // Ordered feed: the audio-thread tap yields resampled 16 kHz samples
        // into a stream; a single consumer drains it so the actor never sees
        // reordered chunks. The consumer also accumulates the samples for the
        // batch correction pass.
        let (stream, continuation) = AsyncStream<[Float]>.makeStream()
        feedContinuation = continuation
        consumerTask = Task { [weak self] in
            for await samples in stream {
                self?.captured.append(contentsOf: samples)
                if let self, let level = Self.rms(of: samples) {
                    self.rmsLevel = level
                }
                _ = try? await mgr.process(samples: samples)
            }
        }

        let engine = AVAudioEngine()
        let input = engine.inputNode
        let format = input.outputFormat(forBus: 0)
        let converter = self.converter
        // The tap runs on a realtime audio thread, so the block must be
        // nonisolated: @Sendable strips the enclosing @MainActor isolation
        // that would otherwise trip a runtime executor assertion and crash.
        // continuation is a value type captured strongly; it is finished in
        // finishSession()/cancelSession() when the tap is removed.
        input.installTap(onBus: 0, bufferSize: Self.tapBufferSize, format: format) { @Sendable buffer, _ in
            guard let samples = try? converter.resampleBuffer(buffer) else { return }
            continuation.yield(samples)
        }
        engine.prepare()
        try engine.start()
        self.engine = engine
    }

    /// Stop the mic, flush remaining audio, and return the streaming transcript
    /// plus the captured 16 kHz samples (for a batch correction pass).
    func finishSession() async -> (streamingText: String, samples: [Float]) {
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop()
        engine = nil

        feedContinuation?.finish()
        feedContinuation = nil
        await consumerTask?.value
        consumerTask = nil

        let final = (try? await manager?.finish()) ?? partial
        let samples = captured
        captured = []
        rmsLevel = 0
        logger.info("Streaming session final: \(final.count) characters (\(samples.count) samples)")
        return (final, samples)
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
        Task { await manager?.reset() }
    }

    // MARK: - Cache

    private var modelFolderURL: URL {
        // Ask FluidAudio which ship a language maps to instead of hardcoding
        // "multilingual" — a latin-script language resolves elsewhere and the
        // cache check would silently look in the wrong place.
        let variant = StreamingNemotronMultilingualAsrManager.languageDirectory(for: language)
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base
            .appendingPathComponent("FluidAudio/Models/nemotron-multilingual/\(variant)/\(chunkMs)ms")
    }

    private var modelsAreCached: Bool {
        FileManager.default.fileExists(atPath: modelFolderURL.appendingPathComponent("metadata.json").path)
    }

    enum StreamingError: Error { case notReady }
}
