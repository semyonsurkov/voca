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

let sampleRate = 16_000

struct Recording {
    let name: String
    let audio: URL
    let reference: String
}

/// Доля ошибочных слов: расстояние редактирования по словам, делённое на число
/// слов эталона. Стандартная метрика для распознавания речи.
func wordErrorRate(reference: [String], hypothesis: [String]) -> Double {
    guard !reference.isEmpty else { return hypothesis.isEmpty ? 0 : 1 }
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
        recordings.append(Recording(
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
        var options = Qwen3DecodingOptions()
        options.language = "ru"
        options.repetitionPenalty = 1.15
        options.noRepeatNgramSize = 3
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
        return ParakeetModel(model: try await ParakeetASRModel.fromPretrained(
            modelId: "aufklarer/Parakeet-TDT-v3-CoreML-INT8-30s", progressHandler: { _, _ in }))
    case "qwen":
        return QwenModel(model: try await Qwen3ASRModel.fromPretrained(
            modelId: "mlx-community/Qwen3-ASR-0.6B-5bit", progressHandler: { _, _ in }))
    case "gigaam":
        let directory = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Voca/models/gigaam-v3", isDirectory: true)
        return GigaAMModel(recognizer: try GigaAMRecognizer(modelDirectory: directory.path))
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
    print("""
    Замер качества распознавания.

      voca-benchmark <каталог набора> <модель> [<модель> ...]

    Рядом с каждым `имя.wav` в каталоге должен лежать `имя.txt` с эталонной
    расшифровкой. Модели: parakeet, qwen, gigaam.
    """)
    exit(2)
}

let setDirectory = URL(fileURLWithPath: arguments[0])
let requestedModels = Array(arguments.dropFirst())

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
        let label = recording.name.padding(toLength: max(recording.name.count, 24), withPad: " ", startingAt: 0)
        print("  \(label)  " + String(format: "WER %5.1f%%  %.2fs на %.2fs речи", rate * 100, elapsed, audioSeconds))
        if rate > 0 {
            print("      эталон:  \(recording.reference)")
            print("      получено: \(text)")
        }
    }

    let averageWER = totalReferenceWords > 0 ? totalErrors / Double(totalReferenceWords) : 0
    summary.append((model.name, averageWER, totalTime, totalAudio))
    print(String(format: "  итого: WER %.1f%%, RTF %.3f\n", averageWER * 100, totalAudio > 0 ? totalTime / totalAudio : 0))
}

print("── сводка ───────────────────────────────")
for row in summary.sorted(by: { $0.wer < $1.wer }) {
    let label = row.model.padding(toLength: 10, withPad: " ", startingAt: 0)
    print("  \(label) " + String(format: "WER %5.1f%%   RTF %.3f", row.wer * 100,
                                  row.audio > 0 ? row.seconds / row.audio : 0))
}
