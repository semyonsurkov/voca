import Foundation

final class GigaAMV4Recognizer {
    static let encoderFilename = "v4_rnnt_encoder.onnx"
    static let decoderFilename = "v4_rnnt_advance.onnx"
    static let tokenizerFilename = "e2e_tokenizer.model"

    private static let maximumThreads = 4
    private static let maximumChunkSeconds = 24.0
    // Запись до 25 секунд проходит целиком, иначе разрез на 24-й секунде может оставить обрывок слова.
    private static let chunkToleranceSeconds = 1.0
    private static let minimumChunkSeconds = 1.0
    private static let e2eHeadIndex = 0

    private let encoder: OnnxSession
    private let decoder: OnnxSession
    private let tokenizer: GigaAMTokenizer
    private let features = GigaAMFeatures(GigaAMFeatureConfig())

    init(modelDirectory: URL) throws {
        let handle = try OnnxRuntime.handle()
        var sessionOptions: OpaquePointer?
        try OnnxRuntime.check(handle.api, handle.api.pointee.CreateSessionOptions(&sessionOptions))
        guard let sessionOptions else {
            throw OnnxRuntimeError.failed("ONNX Runtime не создал настройки сессии GigaAM-v4")
        }
        defer { handle.api.pointee.ReleaseSessionOptions(sessionOptions) }

        let threads = min(Self.maximumThreads, ProcessInfo.processInfo.activeProcessorCount)
        try OnnxRuntime.check(handle.api, handle.api.pointee.SetIntraOpNumThreads(sessionOptions, Int32(threads)))
        try OnnxRuntime.check(handle.api, handle.api.pointee.SetSessionGraphOptimizationLevel(sessionOptions, ORT_ENABLE_ALL))

        encoder = try OnnxSession(
            path: modelDirectory.appendingPathComponent(Self.encoderFilename).path,
            options: sessionOptions, handle: handle
        )
        decoder = try OnnxSession(
            path: modelDirectory.appendingPathComponent(Self.decoderFilename).path,
            options: sessionOptions, handle: handle
        )
        tokenizer = try GigaAMTokenizer(path: modelDirectory.appendingPathComponent(Self.tokenizerFilename).path)
    }

    func transcribe(samples: [Float], sampleRate: Int) throws -> String {
        guard sampleRate == features.config.sampleRate else {
            throw OnnxRuntimeError.failed("GigaAM-v4 ждёт звук \(features.config.sampleRate) Гц, получено \(sampleRate) Гц")
        }
        guard !samples.isEmpty else { return "" }

        let duration = Double(samples.count) / Double(sampleRate)
        guard duration > Self.maximumChunkSeconds + Self.chunkToleranceSeconds else {
            return try transcribeChunk(samples)
        }

        let bounds = GigaAMChunking.bounds(
            totalSeconds: duration,
            silenceMidpoints: GigaAMChunking.silenceMidpoints(samples, sampleRate: sampleRate),
            maximumChunkSeconds: Self.maximumChunkSeconds
        )
        return try bounds.map { bound in
            let start = Int((bound.start * Double(sampleRate)).rounded())
            let end = min(samples.count, Int((bound.end * Double(sampleRate)).rounded()))
            return try transcribeChunk(Array(samples[start..<end]))
        }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    private func transcribeChunk(_ samples: [Float]) throws -> String {
        let speech = SpeechDetector()
        speech.feed(samples: samples, sampleRate: features.config.sampleRate)
        guard speech.hasVoicedFrames else { return "" }
        let minimumSamples = Int(Self.minimumChunkSeconds * Double(features.config.sampleRate))
        let padded = samples.count < minimumSamples
            ? samples + [Float](repeating: 0, count: minimumSamples - samples.count)
            : samples
        let (values, frames) = features.compute(padded)
        let lengths = OnnxTensor(ints: [Int64(frames)], shape: [1])
        let encoded = try encoder.run([
            OnnxTensor(floats: values, shape: [1, Int64(features.config.melCount), Int64(frames)]),
            lengths
        ])
        guard encoded.count == 2 else {
            throw OnnxRuntimeError.failed("GigaAM-v4: неожиданный формат выхода энкодера")
        }

        // Энкодер выдаёт длины первым выходом, а advance принимает их вторым входом.
        let outputs = try decoder.run([encoded[1], encoded[0]])
        guard let tokens = outputs.first, tokens.shape.count == 3, tokens.shape[2] == 1,
              let headCount = Int(exactly: tokens.shape[1]), headCount > Self.e2eHeadIndex else {
            throw OnnxRuntimeError.failed("GigaAM-v4: неожиданный формат выхода декодера")
        }
        return tokenizer.decode(stride(from: Self.e2eHeadIndex, to: tokens.ints.count, by: headCount).map {
            Int(tokens.ints[$0])
        })
    }
}
