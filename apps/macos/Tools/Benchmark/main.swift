// Замер качества распознавания на собственных записях.
//
// Прогоняет набор записей через выбранные модели и считает долю ошибочных
// слов относительно эталона. Нужен, чтобы модель по умолчанию выбиралась по
// числам, а не по впечатлению от нескольких диктовок.
//
// Набор лежит каталогом, где рядом с каждым `имя.wav` лежит `имя.txt` с
// эталонной расшифровкой. Эталон и расшифровка перед сравнением приводятся к
// нижнему регистру без знаков препинания: пунктуацию модели ставят по-разному,
// и штрафовать за неё в метрике по словам значило бы мерить не то.
//
// Запускается через scripts/recognition-benchmark.sh.

import AudioCommon
import Foundation
@preconcurrency import ParakeetASR
@preconcurrency import Qwen3ASR

/// Частота берётся из AudioFormat, а не заводится здесь: тип для того и
/// существует, что она уже задавалась несколькими независимыми литералами,
/// и расхождение с признаками GigaAM не поймала бы ни сборка, ни тест.
let sampleRate = AudioFormat.sampleRate

struct Recording {
    let name: String
    let audio: URL
    let reference: String
}

/// Доля ошибочных слов: расстояние редактирования по словам, делённое на число
/// слов эталона. Стандартная метрика для распознавания речи.
func wordErrorRate(reference: [String], hypothesis: [String]) -> Double {
    guard !reference.isEmpty else { return hypothesis.isEmpty ? 0 : 1 }
    // Пустая расшифровка это удаление всех слов эталона, то есть ошибка
    // целиком. Без этого выхода цикл ниже разворачивался в диапазон 1...0 и
    // ронял весь прогон ровно на том случае, ради которого замер и нужен.
    guard !hypothesis.isEmpty else { return 1 }
    var previous = Array(0...hypothesis.count)
    var current = [Int](repeating: 0, count: hypothesis.count + 1)
    for i in 1...reference.count {
        current[0] = i
        for j in 1...hypothesis.count {
            let substitution = previous[j - 1] + (reference[i - 1] == hypothesis[j - 1] ? 0 : 1)
            current[j] = min(substitution, previous[j] + 1, current[j - 1] + 1)
        }
        previous = current
    }
    return Double(previous[hypothesis.count]) / Double(reference.count)
}

/// Слова без пунктуации и регистра: сравнивается сказанное, а не оформление.
func normalize(_ text: String) -> [String] {
    text.lowercased()
        .replacingOccurrences(of: "ё", with: "е")
        .split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        .map(String.init)
}

func loadRecordings(from directory: URL) throws -> [Recording] {
    let files = try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
    var recordings: [Recording] = []
    for audio in files.filter({ $0.pathExtension == "wav" }).sorted(by: { $0.path < $1.path }) {
        let reference = audio.deletingPathExtension().appendingPathExtension("txt")
        guard let text = try? String(contentsOf: reference, encoding: .utf8) else {
            FileHandle.standardError.write(Data("нет эталона для \(audio.lastPathComponent), запись пропущена\n".utf8))
            continue
        }
        recordings.append(
            Recording(
                name: audio.deletingPathExtension().lastPathComponent,
                audio: audio,
                reference: text.trimmingCharacters(in: .whitespacesAndNewlines)))
    }
    return recordings
}

// MARK: - Модели

protocol BenchmarkModel {
    var name: String { get }
    func transcribe(_ samples: [Float]) throws -> String
}

struct ParakeetModel: BenchmarkModel {
    let name = "parakeet"
    let model: ParakeetASRModel
    func transcribe(_ samples: [Float]) throws -> String {
        model.transcribe(audio: samples, sampleRate: sampleRate, language: "ru")
    }
}

struct QwenModel: BenchmarkModel {
    let name = "qwen"
    let model: Qwen3ASRModel
    func transcribe(_ samples: [Float]) throws -> String {
        // Те же параметры, что в приложении: иначе замер мерил бы чужую
        // настройку и не описывал бы то, что получает человек.
        let options = RecognitionDefaults.qwenOptions(language: "ru", context: nil)
        return model.transcribe(audio: samples, sampleRate: sampleRate, options: options)
    }
}

struct GigaAMModel: BenchmarkModel {
    let name = "gigaam"
    let recognizer: GigaAMRecognizer
    func transcribe(_ samples: [Float]) throws -> String {
        try recognizer.transcribe(samples: samples, sampleRate: sampleRate)
    }
}

func makeModel(_ requested: String) async throws -> BenchmarkModel {
    switch requested {
    case "parakeet":
        return ParakeetModel(
            model: try await ParakeetASRModel.fromPretrained(
                modelId: RecognitionDefaults.parakeetModelId, progressHandler: { _, _ in }))
    case "qwen":
        return QwenModel(
            model: try await Qwen3ASRModel.fromPretrained(
                modelId: RecognitionDefaults.qwenModelId, progressHandler: { _, _ in }))
    case "gigaam":
        return GigaAMModel(recognizer: try GigaAMRecognizer(modelDirectory: GigaAMLocation.modelDirectory.path))
    default:
        throw BenchmarkError.unknownModel(requested)
    }
}

enum BenchmarkError: LocalizedError {
    case unknownModel(String)
    case noRecordings(String)

    var errorDescription: String? {
        switch self {
        case .unknownModel(let name):
            return "неизвестная модель '\(name)'. Допустимые: parakeet, qwen, gigaam"
        case .noRecordings(let path):
            return "в \(path) нет ни одной записи с эталоном"
        }
    }
}

// MARK: - Прогон

let arguments = Array(CommandLine.arguments.dropFirst())
guard arguments.count >= 2 else {
    print(
        """
        Замер качества распознавания.

          voca-benchmark <каталог набора> <модель> [<модель> ...]

        Рядом с каждым `имя.wav` в каталоге должен лежать `имя.txt` с эталонной
        расшифровкой. Модели: parakeet, qwen, gigaam.
        """)
    exit(2)
}

let setDirectory = URL(fileURLWithPath: arguments[0])
let requestedModels = Array(arguments.dropFirst())
let knownModels = ["parakeet", "qwen", "gigaam"]

do {
    if let unknown = requestedModels.first(where: { !knownModels.contains($0) }) {
        throw BenchmarkError.unknownModel(unknown)
    }

    let recordings = try loadRecordings(from: setDirectory)
    guard !recordings.isEmpty else { throw BenchmarkError.noRecordings(setDirectory.path) }

    print("набор: \(recordings.count) записей из \(setDirectory.path)\n")

    var summary: [(model: String, wer: Double, seconds: Double, audio: Double)] = []

    for requested in requestedModels {
        let model = try await makeModel(requested)
        print("── \(model.name) ─────────────────────────────")

        var totalReferenceWords = 0
        var totalErrors = 0.0
        var totalTime = 0.0
        var totalAudio = 0.0

        for recording in recordings {
            let samples = try AudioFileLoader.load(url: recording.audio, targetSampleRate: sampleRate)
            let started = Date()
            let text = try model.transcribe(samples)
            let elapsed = -started.timeIntervalSinceNow

            let reference = normalize(recording.reference)
            let hypothesis = normalize(text)
            let rate = wordErrorRate(reference: reference, hypothesis: hypothesis)
            let audioSeconds = Double(samples.count) / Double(sampleRate)

            totalReferenceWords += reference.count
            totalErrors += rate * Double(reference.count)
            totalTime += elapsed
            totalAudio += audioSeconds

            // Имя выравнивается средствами Swift: %s в printf считает байты,
            // и кириллица в имени файла ломала бы и ширину, и сам вывод.
            // Дополняется вручную: padding(toLength:) меряет в кодовых единицах
            // UTF-16, а count в символах, и на составных символах они расходятся.
            let label = recording.name + String(repeating: " ", count: max(0, 24 - recording.name.count))
            print(
                "  \(label)  " + String(format: "WER %5.1f%%  %.2fs на %.2fs речи", rate * 100, elapsed, audioSeconds))
            if rate > 0 {
                print("      эталон:  \(recording.reference)")
                print("      получено: \(text)")
            }
        }

        let averageWER = totalReferenceWords > 0 ? totalErrors / Double(totalReferenceWords) : 0
        summary.append((model.name, averageWER, totalTime, totalAudio))
        print(
            String(
                format: "  итого: WER %.1f%%, RTF %.3f\n", averageWER * 100, totalAudio > 0 ? totalTime / totalAudio : 0
            ))
    }

    print("── сводка ───────────────────────────────")
    for row in summary.sorted(by: { $0.wer < $1.wer }) {
        let label = row.model + String(repeating: " ", count: max(0, 10 - row.model.count))
        print(
            "  \(label) "
                + String(
                    format: "WER %5.1f%%   RTF %.3f", row.wer * 100,
                    row.audio > 0 ? row.seconds / row.audio : 0))
    }
} catch {
    // Без этого обрамления ошибка на верхнем уровне падает трапом рантайма,
    // а написанные тексты про неизвестную модель и пустой набор человек не
    // увидит никогда.
    FileHandle.standardError.write(Data("ошибка: \(error.localizedDescription)\n".utf8))
    exit(1)
}
