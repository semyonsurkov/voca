// Распознавание GigaAM целиком на Swift: звук, признаки, энкодер, жадное
// декодирование RNN-T, текст.
//
// Перенесено из проекта «Писарь» (github.com/moznoazachem/giga-pisar, MIT,
// Copyright (c) 2026 moznoazachem).

import Foundation

/// Настройки, вычитанные из yaml рядом с моделью.
struct GigaAMModelConfig: Sendable, Equatable {
    var features = GigaAMFeatureConfig()
    var predictionHidden = 320
    var predictionLayers = 1

    /// Разбор нужных строк yaml. Полноценный разбор здесь избыточен: нужны
    /// считаные числа, и все ключи в этом файле уникальны по смыслу.
    ///
    /// Отказывает вслух на двух вещах, которые молча сломали бы расчёт
    /// признаков: окно, не равное размеру преобразования, и центрирование,
    /// которого расчёт не умеет.
    static func load(_ path: String) throws -> GigaAMModelConfig {
        var config = GigaAMModelConfig()
        // Читается без try?: на нечитаемом yaml молчаливый откат к умолчаниям
        // унёс бы с собой обе проверки ниже, и модель поехала бы с чужими
        // параметрами признаков.
        let text: String
        do {
            text = try String(contentsOfFile: path, encoding: .utf8)
        } catch {
            throw OnnxRuntimeError.failed("не прочитался \(path): \(error.localizedDescription)")
        }

        func value(_ key: String) -> String? {
            for line in text.split(separator: "\n") {
                let trimmed = line.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix(key + ":") else { continue }
                return trimmed.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
            }
            return nil
        }
        func number(_ key: String) -> Int? { value(key).flatMap(Int.init) }

        if let melCount = number("features") { config.features.melCount = melCount }
        if let sampleRate = number("sample_rate") { config.features.sampleRate = sampleRate }
        if let fftSize = number("n_fft") { config.features.fftSize = fftSize }
        if let hopLength = number("hop_length") { config.features.hopLength = hopLength }
        if let hidden = number("pred_hidden") { config.predictionHidden = hidden }
        if let layers = number("pred_rnn_layers") { config.predictionLayers = layers }

        if let windowLength = number("win_length"), windowLength != config.features.fftSize {
            throw OnnxRuntimeError.failed(
                "модель просит окно \(windowLength) при размере преобразования \(config.features.fftSize), расчёт признаков такого не умеет"
            )
        }
        if value("center") == "true" {
            throw OnnxRuntimeError.failed("модель просит центрирование кадров, расчёт признаков такого не умеет")
        }
        return config
    }
}

/// Распознаватель GigaAM. Держит три сессии onnxruntime открытыми и считает
/// в том потоке, из которого его позвали: владелец обязан звать его вне
/// главного актора, как это делает `GigaAMEngine`.
final class GigaAMRecognizer {
    /// Предел одного прохода модели. Запись длиннее режется по паузам.
    static let maximumChunkSeconds = 24.0
    /// Насколько можно превысить предел, чтобы не резать запись ради огрызка.
    ///
    /// Без допуска запись в 24.2 с делилась бы на 24 с и 0.2 с, а обрывок в
    /// пятую долю секунды не несёт ни слова и только добавляет прогон.
    /// Проверено на верхней границе полосы: запись ровно 25.00 с проходит
    /// одним проходом энкодера.
    static let chunkToleranceSeconds = 1.0
    /// Столько букв максимум снимается с одного кадра энкодера.
    private static let maximumSymbolsPerFrame = 3
    private static let modelName = "v3_e2e_rnnt"
    /// Выше этого числа потоков прогон не ускоряется, а на ноутбуке отбирает
    /// ядра у интерфейса во время диктовки.
    private static let maximumThreads = 8

    private let encoder: OnnxSession
    private let decoder: OnnxSession
    private let joint: OnnxSession
    private let tokenizer: GigaAMTokenizer
    private let features: GigaAMFeatures
    private let config: GigaAMModelConfig

    init(modelDirectory: String) throws {
        let handle = try OnnxRuntime.handle()

        var created: OpaquePointer?
        try OnnxRuntime.check(handle.api, handle.api.pointee.CreateSessionOptions(&created))
        guard let options = created else {
            throw OnnxRuntimeError.failed("onnxruntime не создал настройки сессии")
        }
        defer { handle.api.pointee.ReleaseSessionOptions(options) }

        let threadCount = min(Self.maximumThreads, ProcessInfo.processInfo.activeProcessorCount)
        try OnnxRuntime.check(handle.api, handle.api.pointee.SetIntraOpNumThreads(options, Int32(threadCount)))
        try OnnxRuntime.check(handle.api, handle.api.pointee.SetSessionGraphOptimizationLevel(options, ORT_ENABLE_ALL))

        config = try GigaAMModelConfig.load("\(modelDirectory)/\(Self.modelName).yaml")
        features = GigaAMFeatures(config.features)

        encoder = try OnnxSession(
            path: "\(modelDirectory)/\(Self.modelName)_encoder.onnx", options: options, handle: handle)
        decoder = try OnnxSession(
            path: "\(modelDirectory)/\(Self.modelName)_decoder.onnx", options: options, handle: handle)
        joint = try OnnxSession(
            path: "\(modelDirectory)/\(Self.modelName)_joint.onnx", options: options, handle: handle)

        // Токенизатор ищется рядом с моделью: в yaml прописан путь с той
        // машины, где делали экспорт, и на любой другой он не существует.
        tokenizer = try GigaAMTokenizer(path: "\(modelDirectory)/\(Self.modelName)_tokenizer.model")
    }

    /// Распознаёт запись любой длины. Не влезающая в один проход режется по
    /// паузам между фразами, а не посреди слова, и склеивается.
    func transcribe(samples: [Float], sampleRate: Int) throws -> String {
        guard sampleRate == config.features.sampleRate else {
            throw OnnxRuntimeError.failed("модель ждёт звук \(config.features.sampleRate) Гц, а пришло \(sampleRate)")
        }

        let totalSeconds = Double(samples.count) / Double(sampleRate)
        if totalSeconds <= Self.maximumChunkSeconds + Self.chunkToleranceSeconds {
            return try transcribe(chunk: samples)
        }

        let bounds = GigaAMChunking.bounds(
            totalSeconds: totalSeconds,
            silenceMidpoints: GigaAMChunking.silenceMidpoints(samples, sampleRate: sampleRate),
            maximumChunkSeconds: Self.maximumChunkSeconds)

        var parts: [String] = []
        for bound in bounds {
            let from = min(samples.count, Int(bound.start * Double(sampleRate)))
            let to = min(samples.count, Int(bound.end * Double(sampleRate)))
            guard to > from else { continue }
            let part = try transcribe(chunk: Array(samples[from..<to]))
            if !part.isEmpty { parts.append(part) }
        }
        return parts.joined(separator: " ")
    }

    /// Распознаёт один кусок, не длиннее предела модели.
    private func transcribe(chunk: [Float]) throws -> String {
        let (values, frames) = features.compute(chunk)
        guard frames > 0 else { return "" }

        let encoded = try encoder.run([
            OnnxTensor(floats: values, shape: [1, Int64(config.features.melCount), Int64(frames)]),
            OnnxTensor(ints: [Int64(features.frameCount(forSamples: chunk.count))], shape: [1]),
        ])
        guard encoded.count >= 2 else {
            throw OnnxRuntimeError.failed("энкодер вернул \(encoded.count) выходов вместо двух")
        }

        let values2 = encoded[0].floats
        let timeSteps = Int(encoded[0].shape[2])
        let depth = Int(encoded[0].shape[1])
        let length = min(Int(encoded[1].ints.first ?? Int64(timeSteps)), timeSteps)

        let ids = try decodeGreedy(encoded: values2, depth: depth, timeSteps: timeSteps, length: length)
        return tokenizer.decode(ids)
    }

    /// Жадное декодирование RNN-T.
    private func decodeGreedy(encoded: [Float], depth: Int, timeSteps: Int, length: Int) throws -> [Int] {
        var hypothesis: [Int] = []
        let zeros = [Float](repeating: 0, count: config.predictionLayers * config.predictionHidden)
        var hidden = zeros
        var cell = zeros
        var label = Int64(tokenizer.blankId)
        // До первой буквы состояние декодера нулевое.
        var started = false

        let stateShape: [Int64] = [Int64(config.predictionLayers), 1, Int64(config.predictionHidden)]
        // Кадр энкодера: элемент (0, d, t) лежит по адресу d * timeSteps + t.
        var frame = [Float](repeating: 0, count: depth)

        for step in 0..<length {
            for index in 0..<depth { frame[index] = encoded[index * timeSteps + step] }

            for _ in 0..<Self.maximumSymbolsPerFrame {
                let predicted = try decoder.run([
                    OnnxTensor(ints: [started ? label : Int64(tokenizer.blankId)], shape: [1, 1]),
                    OnnxTensor(floats: started ? hidden : zeros, shape: stateShape),
                    OnnxTensor(floats: started ? cell : zeros, shape: stateShape),
                ])
                guard predicted.count >= 3 else {
                    throw OnnxRuntimeError.failed("декодер вернул \(predicted.count) выходов вместо трёх")
                }

                // Декодер отдаёт [1, 1, hidden], джойнту нужен [1, hidden, 1]:
                // числа те же, меняется только объявленная форма.
                let logits = try joint.run([
                    OnnxTensor(floats: frame, shape: [1, Int64(depth), 1]),
                    OnnxTensor(floats: predicted[0].floats, shape: [1, Int64(config.predictionHidden), 1]),
                ])
                guard let scores = logits.first?.floats, !scores.isEmpty else {
                    throw OnnxRuntimeError.failed("джойнт вернул пустой выход")
                }

                var best = 0
                var bestScore = -Float.greatestFiniteMagnitude
                for index in 0..<scores.count where scores[index] > bestScore {
                    bestScore = scores[index]
                    best = index
                }
                if best == tokenizer.blankId { break }

                hypothesis.append(best)
                label = Int64(best)
                hidden = predicted[1].floats
                cell = predicted[2].floats
                started = true
            }
        }
        return hypothesis
    }
}
