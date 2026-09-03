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
        let model: String
        let directory: String
        let algorithm: String
        let files: [String: String]
    }

    enum Outcome {
        /// Все файлы совпали с манифестом.
        case verified
        /// Манифеста в сборке нет, проверять не с чем.
        case noManifest
        /// Перечисленные файлы отсутствуют или отличаются.
        case mismatch([String])

        var failureDescription: String? {
            guard case .mismatch(let paths) = self else { return nil }
            let shown = paths.prefix(3).joined(separator: ", ")
            let rest = paths.count > 3 ? " и ещё \(paths.count - 3)" : ""
            return "\(shown)\(rest)"
        }
    }

    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "ModelIntegrity")
    private static let verifiedManifestKey = "parakeet_verified_manifest"

    /// Проверка идёт один раз на версию манифеста: пересчитывать полгигабайта
    /// при каждом запуске незачем, а смена манифеста означает смену модели и
    /// требует новой проверки.
    static func verifyIfNeeded(modelDirectory: URL) -> Outcome {
        guard let manifestData = loadManifestData() else { return .noManifest }
        let manifestDigest = SHA256.hash(data: manifestData).compactMap { String(format: "%02x", $0) }.joined()

        if UserDefaults.standard.string(forKey: verifiedManifestKey) == manifestDigest {
            return .verified
        }

        let outcome = verify(manifestData: manifestData, modelDirectory: modelDirectory)
        if case .verified = outcome {
            UserDefaults.standard.set(manifestDigest, forKey: verifiedManifestKey)
        }
        return outcome
    }

    /// Сбрасывает отметку о проверке: вызывается после удаления модели, чтобы
    /// следующая загрузка проверялась заново.
    static func forgetVerification() {
        UserDefaults.standard.removeObject(forKey: verifiedManifestKey)
    }

    private static func verify(manifestData: Data, modelDirectory: URL) -> Outcome {
        guard let manifest = try? JSONDecoder().decode(Manifest.self, from: manifestData) else {
            logger.error("Model manifest is unreadable")
            return .noManifest
        }
        guard manifest.algorithm == "sha256" else {
            logger.error("Unsupported manifest algorithm: \(manifest.algorithm, privacy: .public)")
            return .noManifest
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
            logger.notice("Model integrity verified: \(manifest.files.count) files")
            return .verified
        }
        logger.error("Model integrity check failed for \(failed.count) file(s)")
        return .mismatch(failed)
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
