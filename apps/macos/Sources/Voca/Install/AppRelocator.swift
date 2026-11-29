import AppKit
import os

/// Переносит приложение в папку программ, если оно запущено из образа,
/// «Загрузок» или другой случайной папки.
///
/// Без этого человек без прав администратора упирался в пароль при
/// перетаскивании на ярлык общей папки «Программы» в образе, хотя приложению
/// хватает личной `~/Applications`.
@MainActor
enum AppRelocator {
    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "Install")
    private static let declinedKey = "relocation_declined"
    /// Сколько ждать, пока прежняя запущенная копия завершится, прежде чем
    /// отправить её в Корзину.
    private static let previousCopyQuitTimeout: TimeInterval = 3
    private static let quitPollInterval: TimeInterval = 0.1

    /// Возвращает `true`, если приложение перенесено и уже перезапускается:
    /// тогда текущему экземпляру больше ничего делать не нужно.
    static func offerRelocationIfNeeded() -> Bool {
        let location = AppLocation.current()
        logger.notice(
            "Launch location: \(String(describing: location.kind), privacy: .public), destination \(AppLocation.destinationFolder.path, privacy: .public)"
        )
        guard location.needsRelocation, !UserDefaults.standard.bool(forKey: declinedKey) else { return false }

        let folder = AppLocation.destinationFolder
        guard ask(folder: folder) else {
            UserDefaults.standard.set(true, forKey: declinedKey)
            logger.notice("Relocation declined")
            return false
        }
        do {
            guard let destination = try install(location, into: folder) else { return false }
            return relaunch(destination, detaching: location.kind)
        } catch {
            logger.error("Relocation failed: \(error.localizedDescription, privacy: .public)")
            showFailure(error)
            return false
        }
    }

    private static func ask(folder: URL) -> Bool {
        NSApp.activate()
        let alert = NSAlert()
        alert.messageText = "Перенести Voca в программы?"
        alert.informativeText = (folder.path as NSString).abbreviatingWithTildeInPath
        alert.addButton(withTitle: "Перенести")
        alert.addButton(withTitle: "Оставить")
        return alert.runModal() == .alertFirstButtonReturn
    }

    private static let bundleName = "Voca.app"

    enum RelocationError: LocalizedError {
        case foreignApp(URL)

        var errorDescription: String? {
            switch self {
            case .foreignApp(let url):
                "В \((url.path as NSString).abbreviatingWithTildeInPath) лежит другое приложение. Переименуйте или уберите его и откройте Voca снова."
            }
        }
    }

    private static func install(_ location: AppLocation, into folder: URL) throws -> URL? {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        // Имя фиксированное: распакованный архив может называться «Voca 2.app»,
        // и под своим именем копия легла бы рядом с прежней, а не вместо неё.
        let destination = folder.appendingPathComponent(bundleName, isDirectory: true)
        let existing = fileManager.fileExists(atPath: destination.path)

        // Путь к запущенному бандлу и к цели может быть записан по-разному
        // (симлинк, фирмлинк тома данных). Если это один и тот же бандл, переносить
        // нечего, а отправка «прежней копии» в Корзину убрала бы само приложение.
        if existing,
            sameItem(destination, location.bundle)
                || location.removableOriginal.map({ sameItem(destination, $0) }) == true
        {
            logger.notice("Already installed at \(destination.path, privacy: .public)")
            return nil
        }
        if existing, Bundle(url: destination)?.bundleIdentifier != Bundle.main.bundleIdentifier {
            throw RelocationError.foreignApp(destination)
        }

        // Новая копия сначала собирается под временным именем: если копирование
        // оборвётся, прежняя установка останется рабочей.
        let staging = folder.appendingPathComponent(".Voca-\(UUID().uuidString).app", isDirectory: true)
        do {
            try fileManager.copyItem(at: location.bundle, to: staging)
            removeQuarantine(from: staging)
            if existing {
                quitRunningCopy(at: destination)
                try fileManager.trashItem(at: destination, resultingItemURL: nil)
            }
            try fileManager.moveItem(at: staging, to: destination)
        } catch {
            try? fileManager.removeItem(at: staging)
            throw error
        }

        // Исходник убирается только после удачной установки и только в
        // Корзину: если что-то пошло не так, человек его вернёт.
        if let original = location.removableOriginal {
            do {
                try fileManager.trashItem(at: original, resultingItemURL: nil)
            } catch {
                logger.notice("Original left in place: \(error.localizedDescription, privacy: .public)")
            }
        }
        logger.notice("Installed to \(destination.path, privacy: .public)")
        return destination
    }

    private static func sameItem(_ lhs: URL, _ rhs: URL) -> Bool {
        let key: Set<URLResourceKey> = [.fileResourceIdentifierKey]
        guard let left = try? lhs.resourceValues(forKeys: key).fileResourceIdentifier,
            let right = try? rhs.resourceValues(forKeys: key).fileResourceIdentifier
        else { return false }
        return left.isEqual(right)
    }

    private static func quitRunningCopy(at bundle: URL) {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.bundleURL?.standardizedFileURL == bundle.standardizedFileURL }
        for app in running { app.terminate() }
        let deadline = Date().addingTimeInterval(previousCopyQuitTimeout)
        while running.contains(where: { !$0.isTerminated }), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(quitPollInterval))
        }
        for app in running where !app.isTerminated { app.forceTerminate() }
    }

    /// Метка карантина приезжает на копию вместе с атрибутами исходника.
    /// Человек уже согласился запустить приложение, и повторное
    /// предупреждение Gatekeeper для той же сборки смысла не несёт.
    private static func removeQuarantine(from bundle: URL) {
        let attribute = "com.apple.quarantine"
        let items = FileManager.default.enumerator(at: bundle, includingPropertiesForKeys: nil)
        removexattr(bundle.path, attribute, XATTR_NOFOLLOW)
        while let item = items?.nextObject() as? URL {
            removexattr(item.path, attribute, XATTR_NOFOLLOW)
        }
    }

    /// Новая копия открывается из отсоединённой оболочки после выхода
    /// текущей: две копии с одним идентификатором одновременно делили бы
    /// перехватчик клавиш и микрофон.
    private static func relaunch(_ destination: URL, detaching kind: AppLocation.Kind) -> Bool {
        var volume = ""
        if case .diskImage(let url) = kind, isMountedDiskImage(url) { volume = url.path }
        let script = """
            while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
            open "$2"
            if [ -n "$3" ]; then hdiutil detach -quiet "$3"; fi
            """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = [
            "-c", script, "sh", String(ProcessInfo.processInfo.processIdentifier), destination.path, volume,
        ]
        do {
            try process.run()
        } catch {
            logger.error("Relaunch failed: \(error.localizedDescription, privacy: .public)")
            showFailure(error)
            return false
        }
        NSApp.terminate(nil)
        return true
    }

    /// Том только для чтения бывает и флешкой с защитой от записи, и сетевой
    /// папкой. Отключается только то, что `hdiutil` знает как смонтированный образ.
    private static func isMountedDiskImage(_ volume: URL) -> Bool {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/hdiutil")
        process.arguments = ["info", "-plist"]
        process.standardOutput = pipe
        guard (try? process.run()) != nil else { return false }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
            let images = plist["images"] as? [[String: Any]]
        else { return false }
        let mountPoints =
            images
            .flatMap { $0["system-entities"] as? [[String: Any]] ?? [] }
            .compactMap { $0["mount-point"] as? String }
        let target = volume.standardizedFileURL.path
        return mountPoints.contains { URL(fileURLWithPath: $0).standardizedFileURL.path == target }
    }

    private static func showFailure(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Не удалось перенести Voca"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
