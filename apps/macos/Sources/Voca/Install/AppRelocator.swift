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
        logger.notice("Launch location: \(String(describing: location.kind), privacy: .public)")
        guard location.needsRelocation, !UserDefaults.standard.bool(forKey: declinedKey) else { return false }

        let folder = AppLocation.destinationFolder
        guard ask(folder: folder) else {
            UserDefaults.standard.set(true, forKey: declinedKey)
            logger.notice("Relocation declined")
            return false
        }
        do {
            let destination = try install(location, into: folder)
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

    private static func install(_ location: AppLocation, into folder: URL) throws -> URL {
        let fileManager = FileManager.default
        try fileManager.createDirectory(at: folder, withIntermediateDirectories: true)
        let destination = folder.appendingPathComponent(location.bundle.lastPathComponent, isDirectory: true)

        if fileManager.fileExists(atPath: destination.path) {
            quitRunningCopy(at: destination)
            try fileManager.trashItem(at: destination, resultingItemURL: nil)
        }
        try fileManager.copyItem(at: location.bundle, to: destination)
        removeQuarantine(from: destination)

        // Исходник убирается только после удачного копирования и только в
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

    private static func quitRunningCopy(at bundle: URL) {
        let running = NSRunningApplication.runningApplications(withBundleIdentifier: Bundle.main.bundleIdentifier ?? "")
            .filter { $0.bundleURL?.standardizedFileURL == bundle.standardizedFileURL }
        running.forEach { $0.terminate() }
        let deadline = Date().addingTimeInterval(previousCopyQuitTimeout)
        while running.contains(where: { !$0.isTerminated }), Date() < deadline {
            RunLoop.current.run(until: Date().addingTimeInterval(quitPollInterval))
        }
        running.filter { !$0.isTerminated }.forEach { $0.forceTerminate() }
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
        if case .diskImage(let url) = kind { volume = url.path }
        let script = """
        while kill -0 "$1" 2>/dev/null; do sleep 0.2; done
        open "$2"
        if [ -n "$3" ]; then hdiutil detach -quiet "$3"; fi
        """
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", script, "sh", String(ProcessInfo.processInfo.processIdentifier), destination.path, volume]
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

    private static func showFailure(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = "Не удалось перенести Voca"
        alert.informativeText = error.localizedDescription
        alert.runModal()
    }
}
