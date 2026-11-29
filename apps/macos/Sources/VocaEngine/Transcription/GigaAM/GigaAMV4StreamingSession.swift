import Foundation

/// Один набор состояний фронтенда, энкодера и RNN-T на запись.
final class GigaAMV4StreamingSession {
    private struct Export: Decodable {
        struct State: Decodable {
            let shape: [Int64]
        }

        struct Frontend: Decodable {
            let states: [State]
        }

        let frontend: Frontend
        let states: [State]
        let subsampling_factor: Int
        let encoder_dim: Int
    }

    private static let prefix = "v4_rnnt_dynamic"
    private static let contextFrames = 4
    private static let maximumThreads = 4
    private static let predictorWidth = 320
    private static let symbolsPerFrame = 3
    private static let packetMilliseconds = 80

    private let frontend: OnnxSession
    private let encoder: OnnxSession
    private let predictor: OnnxSession
    private let joint: OnnxSession
    private let tokenizer: GigaAMTokenizer
    private let features = GigaAMFeatures(GigaAMFeatureConfig())
    private let encoderWidth: Int
    private let blockFrames: Int
    private let initialFrontendState: [OnnxTensor]
    private let initialEncoderState: [OnnxTensor]
    private let initialPredictorState: [OnnxTensor]

    private var wave: [Float] = []
    private var incoming: [Float] = []
    private var melRows: [[Float]]
    private var frontendState: [OnnxTensor] = []
    private var encoderState: [OnnxTensor] = []
    private var predictorState: [OnnxTensor] = []
    private var prediction: OnnxTensor?
    private var tokens: [Int] = []
    private var finished = false
    private(set) var text = ""

    init(modelDirectory: URL) throws {
        let prefix = Self.prefix
        let export = try JSONDecoder().decode(
            Export.self, from: Data(contentsOf: modelDirectory.appendingPathComponent("\(prefix).streaming.json"))
        )
        let handle = try OnnxRuntime.handle()
        var options: OpaquePointer?
        try OnnxRuntime.check(handle.api, handle.api.pointee.CreateSessionOptions(&options))
        guard let options else { throw Self.invalidOutput }
        defer { handle.api.pointee.ReleaseSessionOptions(options) }
        try OnnxRuntime.check(handle.api, handle.api.pointee.SetIntraOpNumThreads(
            options, Int32(min(Self.maximumThreads, ProcessInfo.processInfo.activeProcessorCount))
        ))
        try OnnxRuntime.check(handle.api, handle.api.pointee.SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL))

        func open(_ suffix: String) throws -> OnnxSession {
            try OnnxSession(path: modelDirectory.appendingPathComponent("\(prefix)_\(suffix).onnx").path,
                            options: options, handle: handle)
        }

        frontend = try open("stream_frontend")
        encoder = try open("stream_step")
        predictor = try open("e2e_decoder")
        joint = try open("e2e_joint")
        tokenizer = try GigaAMTokenizer(path: modelDirectory.appendingPathComponent("\(prefix)_e2e_tokenizer.model").path)
        encoderWidth = export.encoder_dim
        blockFrames = export.subsampling_factor * Self.contextFrames
        melRows = Array(repeating: [], count: features.config.melCount)
        initialFrontendState = export.frontend.states.map { Self.zeros($0.shape) }
        initialEncoderState = [Self.scalar(0), Self.scalar(0)] + export.states.map { Self.zeros($0.shape) }
        initialPredictorState = Array(repeating: Self.zeros([1, 1, Int64(Self.predictorWidth)]), count: 2)
        reset()
    }

    func reset() {
        wave.removeAll()
        incoming.removeAll()
        melRows = Array(repeating: [], count: features.config.melCount)
        frontendState = initialFrontendState
        encoderState = initialEncoderState
        predictorState = initialPredictorState
        prediction = nil
        tokens.removeAll()
        finished = false
        text = ""
    }

    func push(_ samples: [Float]) throws -> String {
        guard !finished else { return text }
        incoming.append(contentsOf: samples)
        let packetSize = features.config.sampleRate * Self.packetMilliseconds / 1000
        let ready = incoming.count / packetSize * packetSize
        for start in stride(from: 0, to: ready, by: packetSize) {
            try process(incoming[start..<(start + packetSize)], final: false)
        }
        incoming.removeFirst(ready)
        return text
    }

    func flush() throws -> String {
        guard !finished else { return text }
        finished = true
        try process(incoming[...], final: true)
        incoming.removeAll()
        return text
    }

    private func process(_ samples: ArraySlice<Float>, final: Bool) throws {
        wave.append(contentsOf: samples)
        let mel = features.compute(wave)
        wave.removeFirst(mel.frames * features.config.hopLength)
        for row in melRows.indices {
            melRows[row].append(contentsOf: mel.values[(row * mel.frames)..<((row + 1) * mel.frames)])
        }
        let available = melRows[0].count
        let count = final ? available : available / blockFrames * blockFrames
        guard count > 0 else { return }

        let physical = (count + blockFrames - 1) / blockFrames * blockFrames
        let padding = Array(repeating: Float.zero, count: physical - count)
        var input: [Float] = []
        input.reserveCapacity(melRows.count * physical)
        for row in melRows.indices {
            input.append(contentsOf: melRows[row].prefix(count))
            input.append(contentsOf: padding)
            melRows[row].removeFirst(count)
        }
        let front = try frontend.run([
            OnnxTensor(floats: input, shape: [1, Int64(melRows.count), Int64(physical)]), Self.scalar(count)
        ] + frontendState)
        guard front.count == frontendState.count + 2 else { throw Self.invalidOutput }
        frontendState = Array(front.dropFirst(2))

        let encoded = try encoder.run([front[0], front[1], Self.scalar(Self.contextFrames)] + encoderState)
        guard encoded.count == encoderState.count + 2,
              let valid = encoded[1].ints.first,
              let physicalFrames = encoded[0].shape.last,
              valid >= 0, valid <= physicalFrames,
              encoded[0].floats.count == encoderWidth * Int(physicalFrames) else { throw Self.invalidOutput }
        encoderState = Array(encoded.dropFirst(2))
        try decode(encoded[0], valid: Int(valid), stride: Int(physicalFrames))
        text = tokenizer.decode(tokens)
    }

    private func decode(_ frames: OnnxTensor, valid: Int, stride: Int) throws {
        let vocabulary = tokenizer.blankId + 1
        var position = 0
        var repeats = 0
        while position < valid {
            if prediction == nil {
                let output = try predictor.run([
                    OnnxTensor(ints: [Int64(tokens.last ?? tokenizer.blankId)], shape: [1, 1])
                ] + predictorState)
                guard output.count == 3, output[0].floats.count == Self.predictorWidth else {
                    throw Self.invalidOutput
                }
                predictorState = Array(output.dropFirst())
                prediction = OnnxTensor(floats: output[0].floats, shape: [1, Int64(Self.predictorWidth), 1])
            }
            guard let prediction else { throw Self.invalidOutput }
            let remaining = valid - position
            var window: [Float] = []
            window.reserveCapacity(encoderWidth * remaining)
            for channel in 0..<encoderWidth {
                window.append(contentsOf: frames.floats[(channel * stride + position)..<(channel * stride + valid)])
            }
            let output = try joint.run([
                OnnxTensor(floats: window, shape: [1, Int64(encoderWidth), Int64(remaining)]), prediction
            ])
            guard let logits = output.first?.floats, logits.count == remaining * vocabulary else {
                throw Self.invalidOutput
            }
            var emitted = false
            for offset in 0..<remaining {
                let base = offset * vocabulary
                var best = 0
                for id in 1..<vocabulary where logits[base + id] > logits[base + best] { best = id }
                if best == tokenizer.blankId { continue }
                tokens.append(best)
                self.prediction = nil
                position += offset
                repeats = offset == 0 ? repeats + 1 : 1
                if repeats == Self.symbolsPerFrame {
                    position += 1
                    repeats = 0
                }
                emitted = true
                break
            }
            if !emitted { break }
        }
    }

    private static func scalar(_ value: Int) -> OnnxTensor {
        OnnxTensor(ints: [Int64(value)], shape: [1])
    }

    private static func zeros(_ shape: [Int64]) -> OnnxTensor {
        OnnxTensor(floats: Array(repeating: 0, count: shape.map(Int.init).reduce(1, *)), shape: shape)
    }

    private static var invalidOutput: OnnxRuntimeError {
        .failed("Потоковый GigaAM-v4 вернул данные неожиданной формы")
    }
}
