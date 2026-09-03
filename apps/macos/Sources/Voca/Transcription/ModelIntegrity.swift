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
    /// Локальные модели, файлы которых закреплены манифестом в репозитории.
    /// Речь пользователя проходит через обе, поэтому обе и проверяются.
    enum Model: String {
        /// Пакетное распознавание, каталог `parakeet-tdt-0.6b-v3`.
        case parakeet = "parakeet-manifest"
        /// Живой поток, каталог `nemotron-multilingual/<вариант>/<чанк>ms`.
        case nemotron = "nemotron-manifest"
    }

    struct Manifest: Decodable {
        /// Как модель называют в скрипте и документации. Используется только
        /// в тексте ошибки и в журнале, на сверку не влияет.
        let model: String
        /// Хвост пути от каталога моделей FluidAudio. Именно он сверяется с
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
        /// Манифеста в сборке нет либо он нечитаем. Это отказ, а не пропуск
        /// проверки: сборка без манифеста не выполняет того, что обещано в
        /// docs/install.md, и работать ей нельзя.
        case manifestUnavailable(String)

        var failureDescription: String? {
            switch self {
            case .verified:
                return nil
            case .mismatch(let paths):
                let shown = paths.prefix(3).joined(separator: ", ")
                let rest = paths.count > 3 ? " и ещё \(paths.count - 3)" : ""
                return "\(shown)\(rest)"
            case .manifestUnavailable(let reason):
                return reason
            }
        }
    }

    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "ModelIntegrity")

    /// Проверяет, что манифест вообще пригоден. Вызывается до загрузки модели,
    /// чтобы испорченная сборка не выкачивала 461 МБ ради отказа в конце.
    static func manifestAvailability(for model: Model) -> Outcome {
        switch loadManifest(model) {
        case .success:
            return .verified
        case .failure(let reason):
            return .manifestUnavailable(reason)
        }
    }

    static func verify(_ model: Model, modelDirectory: URL) -> Outcome {
        let manifest: Manifest
        switch loadManifest(model) {
        case .success(let loaded):
            manifest = loaded
        case .failure(let reason):
            return .manifestUnavailable(reason)
        }
        guard modelDirectory.path.hasSuffix(manifest.directory) else {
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

        if failed.isEmpty {
            logger.notice("Model integrity verified: \(manifest.model, privacy: .public), \(manifest.files.count) files")
            return .verified
        }
        logger.error("Model integrity check failed for \(failed.count) file(s)")
        return .mismatch(failed)
    }

    private enum ManifestLoad {
        case success(Manifest)
        case failure(String)
    }

    private static func loadManifest(_ model: Model) -> ManifestLoad {
        guard let url = Bundle.main.url(forResource: model.rawValue, withExtension: "json") else {
            logger.error("\(model.rawValue, privacy: .public).json is missing from the bundle")
            return .failure("файл контрольных сумм отсутствует в сборке")
        }
        guard let data = try? Data(contentsOf: url),
              let manifest = try? JSONDecoder().decode(Manifest.self, from: data) else {
            return .failure("файл контрольных сумм не читается")
        }
        guard manifest.algorithm == "sha256" else {
            return .failure("неизвестный алгоритм \(manifest.algorithm)")
        }
        return .success(manifest)
    }

    /// Файлы модели доходят до сотен мегабайт, поэтому хеш считается потоком,
    /// а не через чтение файла целиком в память.
    private static func sha256(of url: URL) -> String? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        var hasher = SHA256()
        while let chunk = try? handle.read(upToCount: 1 << 20), !chunk.isEmpty {
            hasher.update(data: chunk)
        }
        return hasher.finalize().compactMap { String(format: "%02x", $0) }.joined()
    }
}
