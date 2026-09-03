import CryptoKit
import Foundation
import os

/// Проверка файлов локальной модели распознавания по контрольным суммам,
/// зафиксированным в репозитории.
///
/// Загрузку модели выполняет сторонний пакет, поэтому целостность
/// проверяется поверх него: один и тот же код накрывает и загрузку из сети,
/// и модель, принесённую на машину без интернета руками.
enum ModelIntegrity {
    struct Manifest: Decodable {
        /// Имя каталога модели. Сверяется с проверяемым каталогом, иначе
        /// манифест, снятый с другой модели, молча сошёлся бы по
        /// относительным путям.
        let model: String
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
    /// Отметка лежит внутри каталога модели, а не в UserDefaults: удаление
    /// каталога (в том числе `rm -rf` из инструкции) снимает её вместе с
    /// моделью, и подменённые файлы не могут проехать по чужой отметке.
    private static let stampFileName = ".voca-verified"

    private struct Stamp: Codable {
        let manifestDigest: String
        /// Размер и время изменения каждого файла модели. Полный пересчёт
        /// SHA-256 стоит секунд на полугигабайте, а отпечаток снимается
        /// мгновенно и ловит любую подмену файла на диске.
        let fingerprint: [String: String]
    }

    /// Полный пересчёт идёт, когда отметки нет, манифест сменился или
    /// отпечаток каталога разошёлся. В остальных случаях проверка дешёвая.
    static func verifyIfNeeded(modelDirectory: URL) -> Outcome {
        guard let manifestData = loadManifestData() else {
            return .manifestUnavailable("файл контрольных сумм отсутствует в сборке")
        }
        guard let manifest = decode(manifestData) else {
            return .manifestUnavailable("файл контрольных сумм не читается")
        }
        guard manifest.algorithm == "sha256" else {
            return .manifestUnavailable("неизвестный алгоритм \(manifest.algorithm)")
        }
        guard modelDirectory.lastPathComponent == manifest.model else {
            return .manifestUnavailable("манифест снят с другой модели: \(manifest.model)")
        }

        let manifestDigest = SHA256.hash(data: manifestData)
            .compactMap { String(format: "%02x", $0) }
            .joined()
        let fingerprint = directoryFingerprint(manifest: manifest, modelDirectory: modelDirectory)

        if let stamp = readStamp(in: modelDirectory),
           stamp.manifestDigest == manifestDigest,
           stamp.fingerprint == fingerprint {
            return .verified
        }

        let outcome = verify(manifest: manifest, modelDirectory: modelDirectory)
        if case .verified = outcome {
            writeStamp(Stamp(manifestDigest: manifestDigest, fingerprint: fingerprint), in: modelDirectory)
        }
        return outcome
    }

    private static func verify(manifest: Manifest, modelDirectory: URL) -> Outcome {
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
            logger.notice("Model integrity verified: \(manifest.files.count) files")
            return .verified
        }
        logger.error("Model integrity check failed for \(failed.count) file(s)")
        return .mismatch(failed)
    }

    private static func directoryFingerprint(manifest: Manifest, modelDirectory: URL) -> [String: String] {
        var fingerprint: [String: String] = [:]
        for relativePath in manifest.files.keys {
            let url = modelDirectory.appendingPathComponent(relativePath)
            guard let values = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey]),
                  let size = values.fileSize,
                  let modified = values.contentModificationDate else { continue }
            fingerprint[relativePath] = "\(size):\(modified.timeIntervalSince1970)"
        }
        return fingerprint
    }

    private static func readStamp(in modelDirectory: URL) -> Stamp? {
        let url = modelDirectory.appendingPathComponent(stampFileName)
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(Stamp.self, from: data)
    }

    private static func writeStamp(_ stamp: Stamp, in modelDirectory: URL) {
        let url = modelDirectory.appendingPathComponent(stampFileName)
        guard let data = try? JSONEncoder().encode(stamp) else { return }
        try? data.write(to: url, options: .atomic)
    }

    private static func decode(_ data: Data) -> Manifest? {
        try? JSONDecoder().decode(Manifest.self, from: data)
    }

    private static func loadManifestData() -> Data? {
        guard let url = Bundle.main.url(forResource: "parakeet-manifest", withExtension: "json") else {
            logger.error("parakeet-manifest.json is missing from the bundle")
            return nil
        }
        return try? Data(contentsOf: url)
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
