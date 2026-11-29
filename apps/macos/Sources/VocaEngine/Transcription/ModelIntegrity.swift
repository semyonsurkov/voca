import CryptoKit
import Foundation
import os

/// Проверка файлов локальной модели распознавания по контрольным суммам,
/// зафиксированным в репозитории.
///
/// Загрузку модели выполняет сторонний пакет, поэтому целостность
/// проверяется поверх него: один и тот же код накрывает и загрузку из сети,
/// и модель, принесённую на машину без интернета руками.
///
/// Результат нигде не кешируется намеренно. Полный пересчёт 461 МБ занимает
/// меньше секунды и идёт вне главного актора, а любой кеш пришлось бы где-то
/// хранить: внутри каталога модели он переезжает вместе с ней и снимает
/// проверку с принесённых файлов, снаружи он переживает удаление каталога.
/// Обе схемы уже стоили по дефекту, экономия того не стоит.
enum ModelIntegrity {
    /// Каталог с манифестами контрольных сумм.
    ///
    /// У приложения это ресурсы бандла, у движка — каталог, который он получил
    /// флагом `--manifests` или нашёл рядом со своим бинарником. Значение
    /// выставляется один раз при запуске до первой проверки: манифесты
    /// приходят из одной сборки и во время работы не меняются. По умолчанию
    /// каталога нет: `VocaEngine` не знает про `Bundle.main`, иначе движок вне
    /// бандла молча проверял бы модели по чужому каталогу.
    nonisolated(unsafe) static var manifestsDirectory: URL?

    /// Всё, у чего есть манифест контрольных сумм в сборке. Речь пользователя
    /// проходит через каждую такую модель, поэтому проверяются все.
    protocol Manifested {
        var manifestName: String { get }
    }

    /// Потоковая модель живого ввода: своего перечисления ей не нужно.
    struct StreamingModel: Manifested {
        let manifestName = "nemotron-manifest"
    }

    struct GigaAMStreamingModel: Manifested {
        let manifestName = "gigaam-streaming-manifest"
    }

    struct Manifest: Decodable {
        /// Как модель называют в скрипте и документации. Используется только
        /// в тексте ошибки и в журнале, на сверку не влияет.
        let model: String
        /// Хвост пути от каталога моделей. Именно он сверяется с
        /// проверяемым каталогом: у потоковой модели путь вложенный, и одного
        /// имени каталога не хватило бы.
        let directory: String
        let algorithm: String
        let files: [String: String]
    }

    enum Outcome {
        /// Все файлы совпали с манифестом.
        case verified
        /// Перечисленные файлы отсутствуют или отличаются.
        case mismatch([String])
        /// В каталоге лежит то, чего в манифесте нет. Отличается от
        /// расхождения сумм намеренно: сами файлы модели целы, поэтому
        /// удалять полгигабайта из-за постороннего файла несоразмерно, его
        /// достаточно убрать.
        case unexpectedFiles([String])
        /// Манифеста в сборке нет либо он нечитаем. Это отказ, а не пропуск
        /// проверки: сборка без манифеста не выполняет того, что обещано в
        /// docs/install.md, и работать ей нельзя.
        case manifestUnavailable(String)

        var failureDescription: String? {
            switch self {
            case .verified:
                return nil
            case .mismatch(let paths), .unexpectedFiles(let paths):
                let shown = paths.prefix(3).joined(separator: ", ")
                let rest = paths.count > 3 ? " и ещё \(paths.count - 3)" : ""
                return "\(shown)\(rest)"
            case .manifestUnavailable(let reason):
                return reason
            }
        }
    }

    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "ModelIntegrity")

    /// Лазейка для снятия манифеста с новой модели: первую копию должен
    /// скачать сопровождающий, а скачать её нельзя, пока манифеста нет.
    ///
    /// Компилируется только в отладочной сборке, поэтому в выпускаемом
    /// приложении обойти проверку нечем. Порядок описан в
    /// scripts/model-manifest.sh.
    private static var bootstrapAllowed: Bool {
        #if DEBUG
        ProcessInfo.processInfo.environment["VOCA_MODEL_MANIFEST_BOOTSTRAP"] == "1"
        #else
        false
        #endif
    }

    /// Проверяет, что манифест вообще пригоден. Вызывается до загрузки модели,
    /// чтобы испорченная сборка не выкачивала 461 МБ ради отказа в конце.
    static func manifestAvailability(for model: some Manifested) -> Outcome {
        switch loadManifest(model) {
        case .success:
            return .verified
        case .failure(let reason):
            if bootstrapAllowed {
                logger.notice("Manifest bootstrap: skipping availability check for \(model.manifestName, privacy: .public)")
                return .verified
            }
            return .manifestUnavailable(reason)
        }
    }

    /// Имена файлов, перечисленных в манифесте модели.
    ///
    /// Нужны тем, кто решает, установлена ли модель, до того как считать
    /// суммы: иначе список файлов пришлось бы держать вторым экземпляром
    /// в коде и синхронизировать вручную.
    static func manifestFileNames(_ model: some Manifested) -> [String]? {
        guard case .success(let manifest) = loadManifest(model) else { return nil }
        return Array(manifest.files.keys)
    }

    /// Все файлы из манифеста лежат в каталоге модели.
    ///
    /// По этому признаку модель speech-swift грузится с `offlineMode`: без
    /// него библиотека при каждом подъёме запрашивает у HuggingFace список
    /// файлов, и Voca ходила бы в сеть на каждом запуске. Решение принимается
    /// до загрузки, а не повтором после ошибки: повтор уводил бы в сеть и
    /// ошибку уже установленной модели, а офлайн-проверка библиотеки не видит
    /// недокачанные вспомогательные файлы вроде `vocab.json` у Qwen.
    static func isComplete(_ model: some Manifested, in directory: URL) -> Bool {
        guard let expected = manifestFileNames(model), !expected.isEmpty else { return false }
        return expected.allSatisfy {
            FileManager.default.fileExists(atPath: directory.appendingPathComponent($0).path)
        }
    }

    static func verify(_ model: some Manifested, modelDirectory: URL) -> Outcome {
        let manifest: Manifest
        switch loadManifest(model) {
        case .success(let loaded):
            manifest = loaded
        case .failure(let reason):
            if bootstrapAllowed {
                logger.notice("Manifest bootstrap: accepting \(model.manifestName, privacy: .public) unverified")
                return .verified
            }
            return .manifestUnavailable(reason)
        }
        guard modelDirectory.path.hasSuffix(manifest.directory) else {
            if bootstrapAllowed {
                logger.notice("Manifest bootstrap: directory mismatch accepted for \(model.manifestName, privacy: .public)")
                return .verified
            }
            return .manifestUnavailable("манифест снят с другой модели: \(manifest.model)")
        }

        var failed: [String] = []
        for (relativePath, expected) in manifest.files.sorted(by: { $0.key < $1.key }) {
            let url = modelDirectory.appendingPathComponent(relativePath)
            guard let actual = sha256(of: url) else {
                failed.append(relativePath)
                continue
            }
            if actual != expected { failed.append(relativePath) }
        }

        if !failed.isEmpty {
            logger.error("Model integrity check failed for \(failed.count) file(s)")
            return .mismatch(failed)
        }

        // Лишние файлы проверяются отдельно: перебор только по манифесту
        // оставлял бы незамеченным подложенный файл, который загрузчик
        // подхватит, но удалять из-за него всю модель незачем.
        let extra = unexpectedFiles(in: modelDirectory, manifest: manifest)
        if !extra.isEmpty {
            logger.error("Unexpected files in model directory: \(extra.count)")
            return .unexpectedFiles(extra)
        }

        logger.notice("Model integrity verified: \(manifest.model, privacy: .public), \(manifest.files.count) files")
        return .verified
    }

    /// Файлы в каталоге модели, которых нет в манифесте. Точечные служебные
    /// пропускаются: их не кладёт ни модель, ни приложение.
    private static func unexpectedFiles(in directory: URL, manifest: Manifest) -> [String] {
        guard let enumerator = FileManager.default.enumerator(
            at: directory,
            includingPropertiesForKeys: [.isRegularFileKey]
        ) else { return [] }

        var unexpected: [String] = []
        let base = directory.standardizedFileURL.path
        for case let url as URL in enumerator {
            guard (try? url.resourceValues(forKeys: [.isRegularFileKey]))?.isRegularFile == true else { continue }
            let path = url.standardizedFileURL.path
            guard path.hasPrefix(base) else { continue }
            let relative = String(path.dropFirst(base.count).drop(while: { $0 == "/" }))
            guard !relative.isEmpty, !relative.split(separator: "/").contains(where: { $0.hasPrefix(".") }) else { continue }
            if manifest.files[relative] == nil { unexpected.append(relative) }
        }
        return unexpected
    }

    private enum ManifestLoad {
        case success(Manifest)
        case failure(String)
    }

    private static func loadManifest(_ model: some Manifested) -> ManifestLoad {
        guard let directory = manifestsDirectory else {
            logger.error("No manifests directory configured for \(model.manifestName, privacy: .public)")
            return .failure("каталог контрольных сумм не задан")
        }
        let url = directory.appendingPathComponent("\(model.manifestName).json")
        guard FileManager.default.fileExists(atPath: url.path) else {
            logger.error("\(model.manifestName, privacy: .public).json is missing from the manifests directory")
            return .failure("нет файла контрольных сумм \(url.path)")
        }
        guard let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else {
            return .failure("файл контрольных сумм \(url.path) не читается")
        }
        guard manifest.algorithm == "sha256" else {
            return .failure("неизвестный алгоритм \(manifest.algorithm) в \(url.path)")
        }
        return .success(manifest)
    }

    /// Файлы модели доходят до сотен мегабайт, поэтому хеш считается потоком,
    /// а не через чтение файла целиком в память.
    static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().compactMap { String(format: "%02x", $0) }.joined()
    }
}
