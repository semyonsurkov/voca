import AppKit
import Carbon
import os

/// Inserts text into the active app via synthetic ⌘V.
/// Port of apps/desktop/src-tauri/src/paste.rs
/// Requires Accessibility permission (AXIsProcessTrusted).
@MainActor
enum TextPaster {
    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "Paste")

    /// Сколько ждать, пока целевое приложение станет активным, прежде чем
    /// отказаться от вставки.
    private static let activationTimeout: UInt64 = 600_000_000   // 600 мс
    private static let activationPollInterval: UInt64 = 25_000_000  // 25 мс
    /// Пауза между ⌘V и возвратом буфера: приложение читает буфер обмена
    /// асинхронно, и вернуть содержимое раньше значит вставить чужое.
    private static let pasteSettleDelay: UInt64 = 250_000_000  // 250 мс
    /// Пауза между вставкой и Return: без неё приложение получает Enter
    /// раньше, чем успевает обработать вставленный текст.
    private static let autoSendDelay: UInt64 = 80_000_000  // 80 мс

    enum PasteFailure: LocalizedError {
        case clipboardWriteFailed
        case targetAppNeverActivated

        var errorDescription: String? {
            let locale = LocalizationManager.currentLocale
            switch self {
            case .clipboardWriteFailed:
                return String(localized: "Не удалось записать текст в буфер обмена. Текст сохранён в истории.", locale: locale)
            case .targetAppNeverActivated:
                return String(localized: "Приложение, куда вставлялся текст, не вышло на передний план. Текст сохранён в истории.", locale: locale)
            }
        }
    }

    /// Вставляет `text` в ранее активное приложение через синтетический ⌘V.
    ///
    /// Расшифровка попадает в системный буфер обмена, и это видно всем
    /// менеджерам буфера, поэтому она лежит там ровно столько, сколько нужно
    /// на вставку: по завершении буфер возвращается к прежнему содержимому, а
    /// если прежнего не было или вставка сорвалась, очищается.
    static func paste(
        text: String,
        autoSend: Bool = false,
        into targetApp: NSRunningApplication? = nil
    ) async throws {
        let pb = NSPasteboard.general
        let savedItems = pb.pasteboardItems?.compactMap { item -> NSPasteboardItem? in
            let copy = NSPasteboardItem()
            for type in item.types {
                if let data = item.data(forType: type) {
                    copy.setData(data, forType: type)
                }
            }
            return copy
        }

        pb.clearContents()
        guard pb.setString(text, forType: .string) else {
            restoreClipboard(savedItems)
            throw PasteFailure.clipboardWriteFailed
        }

        do {
            try await activateTargetApp(targetApp)
        } catch {
            restoreClipboard(savedItems)
            throw error
        }

        logger.notice("Pasting \(text.count) chars into \(targetApp?.localizedName ?? "frontmost", privacy: .public)")
        sendCmdV()

        if autoSend {
            try? await Task.sleep(nanoseconds: autoSendDelay)
            sendReturn()
        }

        try? await Task.sleep(nanoseconds: pasteSettleDelay)
        restoreClipboard(savedItems)
    }

    /// Ждёт, пока целевое приложение действительно станет активным, вместо
    /// фиксированной паузы: на загруженной машине 150 мс не хватало, и ⌘V
    /// уходил в предыдущее окно.
    private static func activateTargetApp(_ targetApp: NSRunningApplication?) async throws {
        guard let app = targetApp else { return }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier { return }

        app.activate(options: [])
        var waited: UInt64 = 0
        while waited < activationTimeout {
            try? await Task.sleep(nanoseconds: activationPollInterval)
            waited += activationPollInterval
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier { return }
        }
        throw PasteFailure.targetAppNeverActivated
    }

    /// Возврат прежнего содержимого, а при его отсутствии очистка: оставить
    /// расшифровку в буфере после вставки нельзя.
    private static func restoreClipboard(_ savedItems: [NSPasteboardItem]?) {
        let pb = NSPasteboard.general
        pb.clearContents()
        if let items = savedItems, !items.isEmpty {
            pb.writeObjects(items)
        }
    }

    // MARK: - CGEvent helpers

    private static func sendCmdV() {
        let src = CGEventSource(stateID: .hidSystemState)
        let keyDown = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true)
        let keyUp = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
        keyDown?.flags = .maskCommand
        keyUp?.flags = .maskCommand
        keyDown?.post(tap: .cgAnnotatedSessionEventTap)
        keyUp?.post(tap: .cgAnnotatedSessionEventTap)
    }

    private static func sendReturn() {
        let src = CGEventSource(stateID: .hidSystemState)
        let down = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Return), keyDown: true)
        let up = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_Return), keyDown: false)
        // Without an explicit flags override, the event inherits whatever
        // modifier state CGEventSource currently reports (e.g. a lingering
        // Shift/Control bit), turning a plain Enter into Shift+Enter
        // (newline instead of submit) in chat-style composers.
        down?.flags = []
        up?.flags = []
        down?.post(tap: .cgAnnotatedSessionEventTap)
        up?.post(tap: .cgAnnotatedSessionEventTap)
    }

    // MARK: - Permission check

    static var isAccessibilityGranted: Bool {
        AXIsProcessTrusted()
    }

    /// Triggers the system Accessibility prompt and registers Voca in the list.
    /// Needed after a rebuild: an ad-hoc signature change invalidates the grant,
    /// so synthetic ⌘V stops being delivered until the user re-enables it.
    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }
}
