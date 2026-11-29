import Foundation
import SwiftData
import os

/// Single shared ModelContainer — used by DictationModel (writes) and HistoryView (reads via @Query).
enum AppContainer {
    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "Storage")
    private static let ownerOnlyDirectory = 0o700
    private static let ownerOnlyFile = 0o600
    private static let sqliteSidecarSuffixes = ["", "-wal", "-shm"]
    /// Сколько байт заголовка базы читать в поисках имени нашей таблицы:
    /// схема SQLite лежит на первых страницах файла.
    private static let legacyHeaderProbeBytes = 256 * 1024

    /// Путь отложенной в сторону нечитаемой базы. Ненулевое значение означает,
    /// что человек открыл приложение с пустой историей не потому, что её не
    /// было, и он должен об этом узнать, а не гадать.
    ///
    /// Считается вместе с контейнером, а не присваивается отложенной задачей:
    /// иначе значение появлялось бы после того, как окно истории уже
    /// отрисовано, и предупреждение не показалось бы вовсе.
    static let quarantinedStorePath: String? = containerAndQuarantine.quarantined

    /// Каталог данных задан явно, а не отдан на выбор SwiftData: путь попадает
    /// в docs/security-data-map.md, и человек должен находить по нему ровно те
    /// файлы, которые там описаны.
    static let dataDirectory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("com.semyonsurkov.voca", isDirectory: true)
    }()

    static let storeURL = dataDirectory.appendingPathComponent("history.store")

    /// Где SwiftData держал базу, пока путь не был задан явно: общий для всех
    /// несэндбоксных приложений файл в корне Application Support с правами 644.
    private static let legacyStoreURL: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("default.store")
    }()

    static var shared: ModelContainer { containerAndQuarantine.container }

    private static let containerAndQuarantine: (container: ModelContainer, quarantined: String?) = {
        prepareDataDirectory()
        adoptLegacyStoreIfNeeded()
        do {
            let container = try makeContainer()
            restrictStoreFiles()
            return (container, nil)
        } catch {
            // Нечитаемую базу не удаляем: человек мог потратить на эту историю
            // месяцы, и молча стереть её хуже, чем оставить файл рядом.
            logger.error("History store unreadable, quarantining: \(error.localizedDescription)")
            let quarantined = quarantineStore()
            do {
                let container = try makeContainer()
                restrictStoreFiles()
                return (container, quarantined)
            } catch {
                fatalError("SwiftData init failed after quarantine: \(error)")
            }
        }
    }()

    /// Вызывается после каждой записи в базу: SQLite пересоздаёт файлы `-wal`
    /// и `-shm` с правами по умолчанию, поэтому одной установки при старте мало.
    static func restrictStoreFiles() {
        for suffix in sqliteSidecarSuffixes {
            let url = URL(fileURLWithPath: storeURL.path + suffix)
            guard FileManager.default.fileExists(atPath: url.path) else { continue }
            setPosixPermissions(ownerOnlyFile, at: url)
        }
    }

    private static func makeContainer() throws -> ModelContainer {
        try ModelContainer(
            for: Schema(versionedSchema: VocaSchemaV1.self),
            migrationPlan: VocaMigrationPlan.self,
            configurations: ModelConfiguration(url: storeURL)
        )
    }

    /// Переносит историю из общего `default.store` в каталог приложения.
    /// Файл именно переносится, а не копируется: оставленная копия лежала бы
    /// в общем каталоге с правами на чтение для всех, ради чего всё и затевалось.
    ///
    /// Схему базы SwiftData приводит к текущей сам, когда открывает её после
    /// переноса, поэтому здесь достаточно убедиться, что база наша: общее имя
    /// `default.store` мог занять другой несэндбоксный клиент SwiftData, и
    /// трогать чужие данные нельзя.
    private static func adoptLegacyStoreIfNeeded() {
        let fm = FileManager.default
        guard fm.fileExists(atPath: legacyStoreURL.path),
            !fm.fileExists(atPath: storeURL.path),
            legacyStoreBelongsToVoca()
        else { return }

        for suffix in sqliteSidecarSuffixes {
            let source = URL(fileURLWithPath: legacyStoreURL.path + suffix)
            let destination = URL(fileURLWithPath: storeURL.path + suffix)
            guard fm.fileExists(atPath: source.path) else { continue }
            do {
                try fm.moveItem(at: source, to: destination)
            } catch {
                logger.error(
                    "Failed to move \(source.lastPathComponent, privacy: .public): \(error.localizedDescription)")
            }
        }
        logger.notice("History store adopted from the shared Application Support location")
    }

    /// Core Data именует таблицу модели `ZTRANSCRIPTENTRY`, и это имя лежит в
    /// `sqlite_master` открытым текстом. Читать заголовок дешевле и безопаснее,
    /// чем открывать чужую базу движком SwiftData.
    private static func legacyStoreBelongsToVoca() -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: legacyStoreURL) else { return false }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: legacyHeaderProbeBytes), !head.isEmpty else { return false }
        guard let marker = "ZTRANSCRIPTENTRY".data(using: .ascii) else { return false }
        return head.range(of: marker) != nil
    }

    private static func quarantineStore() -> String? {
        let stamp = ISO8601DateFormatter().string(from: Date()).replacingOccurrences(of: ":", with: "-")
        var mainStorePath: String?
        for suffix in sqliteSidecarSuffixes {
            let source = URL(fileURLWithPath: storeURL.path + suffix)
            guard FileManager.default.fileExists(atPath: source.path) else { continue }
            let destination = URL(fileURLWithPath: "\(storeURL.path).unreadable-\(stamp)\(suffix)")
            try? FileManager.default.moveItem(at: source, to: destination)
            if suffix.isEmpty { mainStorePath = destination.path }
        }
        return mainStorePath
    }

    private static func prepareDataDirectory() {
        let fm = FileManager.default
        do {
            if !fm.fileExists(atPath: dataDirectory.path) {
                try fm.createDirectory(
                    at: dataDirectory,
                    withIntermediateDirectories: true,
                    attributes: [.posixPermissions: ownerOnlyDirectory]
                )
            } else {
                setPosixPermissions(ownerOnlyDirectory, at: dataDirectory)
            }
        } catch {
            logger.error("Failed to prepare data directory: \(error.localizedDescription)")
        }
    }

    private static func setPosixPermissions(_ mode: Int, at url: URL) {
        do {
            try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
        } catch {
            logger.error(
                "Failed to set permissions on \(url.lastPathComponent, privacy: .public): \(error.localizedDescription)"
            )
        }
    }
}
