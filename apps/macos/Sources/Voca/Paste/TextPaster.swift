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
        case secureInputActive
        case clipboardWriteFailed
        case targetUnavailable

        var errorDescription: String? {
            let locale = LocalizationManager.currentLocale
            switch self {
            case .secureInputActive:
                return String(
                    localized: "Защищённый ввод активен, вставить сама Voca не может. Текст скопирован в буфер обмена, нажмите ⌘V.",
                    locale: locale
                )
            case .targetUnavailable:
                return String(localized: "Поле ввода изменилось или недоступно. Текст сохранён в истории.", locale: locale)
            case .clipboardWriteFailed:
                return String(localized: "Не удалось записать текст в буфер обмена. Текст сохранён в истории.", locale: locale)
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
        into targetApp: NSRunningApplication? = nil,
        target: FocusedTextTarget?,
        expectedInputRevision: UInt64
    ) async throws {
        // Нельзя ни активировать чужое окно, ни менять буфер, пока нет
        // подтверждённого поля, в которое должна попасть расшифровка.
        guard expectedInputRevision == GlobalHotkey.shared.foreignInputRevision else {
            logger.notice("Paste refused: another app took the input during dictation")
            throw PasteFailure.targetUnavailable
        }
        guard let target else {
            logger.notice("Paste refused: no known text field")
            throw PasteFailure.targetUnavailable
        }
        guard target.hasOriginalSelection else {
            logger.notice("Paste refused: the field is no longer the one captured")
            throw PasteFailure.targetUnavailable
        }

        try await activateTargetApp(targetApp)

        // Активация содержит await: пока она идёт, пользователь мог перейти
        // в другое поле. Перед первой побочной операцией подтверждаем цель
        // ещё раз.
        guard expectedInputRevision == GlobalHotkey.shared.foreignInputRevision,
              target.hasOriginalSelection else {
            logger.notice("Paste refused: the field changed while activating the target app")
            throw PasteFailure.targetUnavailable
        }

        // Причины отказа разделены: у каждой своё лечение, а общий текст про
        // недоступное поле не подсказывал человеку ничего.
        guard !LiveTyper.isSecureInputActive else {
            // Синтетические нажатия при защищённом вводе система не доставляет,
            // а буфер обмена работает. Поэтому текст остаётся в буфере и
            // прежнее содержимое не восстанавливается: человек вставит его
            // своей настоящей клавишей.
            let pasteboard = NSPasteboard.general
            pasteboard.clearContents()
            let written = pasteboard.setString(text, forType: .string)
            logger.notice("Paste refused: secure input is active, text left in the clipboard \(written, privacy: .public)")
            throw written ? PasteFailure.secureInputActive : PasteFailure.clipboardWriteFailed
        }
        let revision = GlobalHotkey.shared.foreignInputRevision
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

        let writtenChangeCount = pb.changeCount
        defer {
            if pb.changeCount == writtenChangeCount { restoreClipboard(savedItems) }
        }

        logger.notice("Pasting \(text.count) chars into \(targetApp?.localizedName ?? "frontmost", privacy: .public)")
        sendCmdV()

        if autoSend {
            try await Task.sleep(nanoseconds: autoSendDelay)
            // Enter отправляет содержимое поля, поэтому он идёт только после
            // подтверждения, что вставка действительно состоялась. Иначе
            // неудачное ⌘V отправило бы то, что человек написал до диктовки.
            guard target.ownsInsertedText(text) else {
                logger.notice("Auto-send cancelled: the pasted text is not in the field")
                throw PasteFailure.targetUnavailable
            }
            guard revision == GlobalHotkey.shared.foreignInputRevision,
                  target.isCurrent,
                  targetApp == nil || NSWorkspace.shared.frontmostApplication?.processIdentifier == targetApp?.processIdentifier,
                  !LiveTyper.isSecureInputActive else { throw PasteFailure.targetUnavailable }
            sendReturn()
        }

        try await Task.sleep(nanoseconds: pasteSettleDelay)
    }

    /// Ждёт, пока целевое приложение станет активным, но не дольше потолка.
    ///
    /// Ожидание факта вместо фиксированной паузы ускоряет обычный случай: на
    /// загруженной машине 150 мс не хватало, и ⌘V уходил в предыдущее окно.
    ///
    /// Истёкший потолок сам по себе вставку не отменяет. Приложение фонового
    /// типа передним планом не становится вовсе, и на нём отказ по таймауту
    /// давал человеку ошибку вместо текста при полностью исправной вставке.
    /// Адресность обеспечивают проверки владения полем, которые сравнивают
    /// переднее приложение с захваченным перед самой отправкой ⌘V, поэтому
    /// вставка в чужое окно исключена и без жёсткого отказа здесь.
    private static func activateTargetApp(_ targetApp: NSRunningApplication?) async throws {
        guard let app = targetApp else { return }
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier { return }

        guard !app.isTerminated else { throw PasteFailure.targetUnavailable }
        if !app.activate(options: []) {
            logger.notice("Target app declined activation, relying on ownership checks")
        }
        var waited: UInt64 = 0
        while waited < activationTimeout {
            try await Task.sleep(nanoseconds: activationPollInterval)
            waited += activationPollInterval
            if NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier { return }
        }
        logger.notice("Target app did not come forward in time, relying on ownership checks")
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
        keyDown?.setIntegerValueField(.eventSourceUserData, value: LiveTyper.eventSignature)
        keyUp?.setIntegerValueField(.eventSourceUserData, value: LiveTyper.eventSignature)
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
        down?.setIntegerValueField(.eventSourceUserData, value: LiveTyper.eventSignature)
        up?.setIntegerValueField(.eventSourceUserData, value: LiveTyper.eventSignature)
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
