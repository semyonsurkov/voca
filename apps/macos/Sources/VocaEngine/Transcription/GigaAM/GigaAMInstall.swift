// Где лежит GigaAM и как она попадает на машину.
//
// Voca выпускает собственный ONNX-экспорт GigaAM и управляет его каталогом
// отдельно от кеша моделей speech-swift.

import Foundation
import os

enum GigaAMInstall {
    /// Архив с весами. Версия закреплена ссылкой на конкретный релиз, потому
    /// что «последняя» ломала бы проверку контрольной суммы при каждом
    /// обновлении на той стороне.
    static let archiveURL = URL(string: "https://github.com/semyonsurkov/voca/releases/download/gigaam-v4-onnx-v1/gigaam-v4-onnx.tar.gz")!
    /// Сумма архива целиком. Файлы внутри дополнительно сверяются с манифестом
    /// после распаковки.
    static let archiveSHA256 = "5f3588215fbc9d7217f09c3af8acfc3bf6054ba3b31998822b2705a39f0498ee"
    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "GigaAM")

    // Путь живёт в GigaAMLocation: его же читает инструмент замера, которому
    // весь остальной установщик не нужен.
    static var directoryName: String { GigaAMLocation.directoryName }
    static var modelsDirectory: URL { GigaAMLocation.modelsDirectory }
    static var modelDirectory: URL { GigaAMLocation.modelDirectory }
    static let streamingDirectoryName = "gigaam-v4-streaming"
    static var streamingDirectory: URL {
        modelsDirectory.appendingPathComponent(streamingDirectoryName, isDirectory: true)
    }
    private static let streamingArchiveURL = URL(string: "https://github.com/semyonsurkov/voca/releases/download/gigaam-v4-onnx-v1/gigaam-v4-streaming-onnx.tar.gz")!
    private static let streamingArchiveSHA256 = "f48d04a7cfd7ff8cc2662809b65095e3c7753db57026c2336fc1259a55036441"

    static func downloadStreaming() async throws {
        try await install(archiveURL: streamingArchiveURL, archiveSHA256: streamingArchiveSHA256,
                          modelDirectory: streamingDirectory, progress: { _ in })
    }

    /// Скачивает архив и распаковывает его в каталог модели.
    ///
    /// Архив проверяется по сумме до распаковки: распаковывать неизвестное
    /// содержимое в каталог приложения нельзя. Готовое дерево переносится на
    /// место одним движением, поэтому обрыв на середине не оставляет
    /// полуустановленную модель, которую следующий запуск примет за целую.
    static func download(progress: @escaping @Sendable (Double) -> Void) async throws {
        try await install(archiveURL: archiveURL, archiveSHA256: archiveSHA256,
                          modelDirectory: modelDirectory, progress: progress)
    }

    private static func install(
        archiveURL: URL, archiveSHA256: String, modelDirectory: URL,
        progress: @escaping @Sendable (Double) -> Void
    ) async throws {
        let temporary = FileManager.default.temporaryDirectory
            .appendingPathComponent("voca-gigaam-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: temporary, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: temporary) }

        let archive = temporary.appendingPathComponent("gigaam.tar.gz")
        try await download(archiveURL, to: archive, progress: progress)

        guard let actual = ModelIntegrity.sha256(of: archive) else {
            throw TranscriptionError.localModelUnavailable("не посчиталась сумма скачанного архива GigaAM")
        }
        guard actual == archiveSHA256 else {
            // Человеку сумма не нужна, а чинится расхождение обновлением
            // archiveSHA256, поэтому фактическое значение идёт в журнал:
            // иначе его пришлось бы считать отдельной командой руками.
            logger.error("сумма архива GigaAM не совпала: ожидалась \(archiveSHA256, privacy: .public), получена \(actual, privacy: .public)")
            // Не modelIntegrityFailed: его текст обещает, что модель удалена и
            // её надо загрузить заново, а здесь ничего не устанавливалось и
            // повторная загрузка даст тот же результат. Сумма закреплена в
            // коде, поэтому расхождение означает пересобранный релиз на той
            // стороне, и чинится оно обновлением archiveSHA256.
            throw TranscriptionError.localModelUnavailable("скачанный архив GigaAM не совпал с ожидаемой суммой, установка не выполнена")
        }

        let unpacked = temporary.appendingPathComponent("unpacked", isDirectory: true)
        try FileManager.default.createDirectory(at: unpacked, withIntermediateDirectories: true)
        try untar(archive, into: unpacked)

        let inner = unpacked.appendingPathComponent(modelDirectory.lastPathComponent, isDirectory: true)
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: inner.path, isDirectory: &isDirectory), isDirectory.boolValue else {
            throw TranscriptionError.localModelUnavailable("в архиве GigaAM нет каталога с весами")
        }
        try Task.checkCancellation()

        try FileManager.default.createDirectory(at: modelsDirectory, withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: modelDirectory.path) {
            try FileManager.default.removeItem(at: modelDirectory)
        }
        try FileManager.default.moveItem(at: inner, to: modelDirectory)
        logger.notice("GigaAM установлена")
    }

    // MARK: - Мелочи

    /// Архив весит больше двухсот мегабайт, поэтому качается сразу в файл.
    /// Ход загрузки приходит из делегата: без него единственная альтернатива
    /// это собирать архив в памяти целиком.
    private static func download(_ url: URL, to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let reporter = DownloadProgress(report: progress)
        let session = URLSession(configuration: .default, delegate: reporter, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }

        let (temporary, response) = try await session.download(from: url)
        // Без проверки кода ответа страница ошибки или ответ прокси легли бы
        // на диск как «архив» и провалились бы на сверке суммы, показав
        // человеку разговор про целостность вместо разговора про сеть.
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            // Файл уже лежит во временном каталоге и передан нам во владение:
            // на успешном пути он уезжает moveItem, здесь его убираем сами.
            try? FileManager.default.removeItem(at: temporary)
            throw TranscriptionError.localModelUnavailable("не удалось скачать архив GigaAM: ответ \(http.statusCode) от \(url.host ?? "источника")")
        }
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: temporary, to: destination)
        progress(1.0)
    }

    private final class DownloadProgress: NSObject, URLSessionDownloadDelegate {
        private let report: @Sendable (Double) -> Void
        private var lastReported = 0.0

        init(report: @escaping @Sendable (Double) -> Void) {
            self.report = report
        }

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didFinishDownloadingTo location: URL) {}

        func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                        didWriteData: Int64, totalBytesWritten: Int64,
                        totalBytesExpectedToWrite: Int64) {
            guard totalBytesExpectedToWrite > 0 else { return }
            let fraction = Double(totalBytesWritten) / Double(totalBytesExpectedToWrite)
            // Доклад раз в процент: чаще обновлять интерфейс незачем.
            guard fraction - lastReported >= 0.01 else { return }
            lastReported = fraction
            report(fraction)
        }
    }

    private static func untar(_ archive: URL, into directory: URL) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/tar")
        process.arguments = ["-xzf", archive.path, "-C", directory.path]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            throw TranscriptionError.localModelUnavailable("архив GigaAM не распаковался (код \(process.terminationStatus))")
        }
    }
}
