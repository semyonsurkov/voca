// Владелец вычислений GigaAM вне главного актора.
//
// Тот же приём, что у `RecognitionEngine` для моделей speech-swift: главный
// актор держит состояние интерфейса, а распознавание считается здесь, иначе
// перехватчик горячих клавиш замирает вместе с интерфейсом на время прогона.

import Foundation
import os

actor GigaAMEngine {
    private var recognizer: GigaAMRecognizer?
    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "GigaAM")

    var isLoaded: Bool { recognizer != nil }

    func load(modelDirectory: String) throws {
        guard recognizer == nil else { return }
        let started = CFAbsoluteTimeGetCurrent()
        recognizer = try GigaAMRecognizer(modelDirectory: modelDirectory)
        let elapsed = CFAbsoluteTimeGetCurrent() - started
        logger.notice("GigaAM поднята за \(elapsed, format: .fixed(precision: 2))s")
    }

    func unload() {
        recognizer = nil
    }

    func transcribe(samples: [Float], sampleRate: Int) throws -> String {
        guard let recognizer else {
            throw TranscriptionError.localModelUnavailable("Модель GigaAM выгружена")
        }

        let started = CFAbsoluteTimeGetCurrent()
        let text = try recognizer.transcribe(samples: samples, sampleRate: sampleRate)
        let elapsed = CFAbsoluteTimeGetCurrent() - started
        let duration = Double(samples.count) / Double(sampleRate)
        // notice, а не info: info на диск не пишется, а эти числа нужны, чтобы
        // сравнивать модели по фактическим прогонам.
        let rtf = duration > 0 ? elapsed / duration : 0
        logger.notice("gigaamV3: \(elapsed, format: .fixed(precision: 2))s на \(duration, format: .fixed(precision: 2))s речи, RTF \(rtf, format: .fixed(precision: 3))")

        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
