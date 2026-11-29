import AppKit
import Carbon
import os

/// Inserts text into the active app via synthetic ⌘V.
/// Requires Accessibility permission (AXIsProcessTrusted).
@MainActor
enum TextPaster {
    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "Paste")

    /// Сколько ждать, пока целевое приложение станет активным, прежде чем
    /// отказаться от вставки.
    private static let activationTimeout: UInt64 = 600_000_000  // 600 мс
    private static let activationPollInterval: UInt64 = 25_000_000  // 25 мс
    /// Пауза между ⌘V и возвратом буфера: приложение читает буфер обмена
    /// асинхронно, и вернуть содержимое раньше значит вставить чужое.
    private static let pasteSettleDelay: UInt64 = 250_000_000  // 250 мс
    /// Пауза между вставкой и Return: без неё приложение получает Enter
    /// раньше, чем успевает обработать вставленный текст.
    private static let autoSendDelay: UInt64 = 80_000_000  // 80 мс
    /// Шаг и потолок ожидания подтверждения вставки перед Enter. Ghostty
    /// обновляет значение поля для Accessibility примерно через 500 мс после
    /// вставки, потолок взят с запасом сверху.
    private static let pasteConfirmPollInterval: UInt64 = 50_000_000  // 50 мс
    private static let pasteConfirmTimeout: UInt64 = 800_000_000  // 800 мс

    enum PasteFailure: LocalizedError {
        case secureInputActive
        case clipboardWriteFailed
        case targetUnavailable

        var errorDescription: String? {
            let locale = LocalizationManager.currentLocale
            switch self {
            case .secureInputActive:
                return String(
                    localized:
                        "Защищённый ввод активен, вставить сама Voca не может. Текст скопирован в буфер обмена, нажмите ⌘V.",
                    locale: locale
                )
            case .targetUnavailable:
                return String(localized: "Текст не попал в поле ввода. Он сохранён в истории.", locale: locale)
            case .clipboardWriteFailed:
                return String(
                    localized: "Не удалось записать текст в буфер обмена. Текст сохранён в истории.", locale: locale)
            }
        }
    }

    /// Кладёт расшифровку в буфер для ручной вставки, когда вставить самой
    /// Voca некуда или нельзя. Пометка временной просит менеджеры буфера не
    /// сохранять её в своей истории.
    static func copyForManualPaste(_ text: String) -> Bool {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: transientType)
        return pasteboard.writeObjects([item])
    }

    private static let transientType = NSPasteboard.PasteboardType("org.nspasteboard.TransientType")

    /// Вставляет `text` в поле `target` приложения `targetApp` через
    /// синтетический ⌘V.
    ///
    /// Расшифровка лежит в буфере обмена ровно столько, сколько нужно на
    /// вставку, с пометкой временной: потом буфер возвращается к прежнему
    /// содержимому или очищается. Если после активации приложения поле уже не
    /// в фокусе, бросается `targetUnavailable`, и вызывающий оставляет текст в
    /// буфере для ручной вставки.
    static func paste(
        text: String,
        autoSend: Bool = false,
        into targetApp: NSRunningApplication? = nil,
        target: FocusedTextTarget
    ) async throws {
        try await activateTargetApp(targetApp)
        // Активация ждёт до 600 мс, и за это время человек мог уйти в другое
        // приложение: ⌘V без повторной проверки ушёл бы туда.
        guard target.isCurrent else {
            logger.notice("Paste refused: the target changed while activating")
            throw PasteFailure.targetUnavailable
        }

        // Причины отказа разделены: у каждой своё лечение, а общий текст про
        // недоступное поле не подсказывал человеку ничего.
        guard !LiveTyper.isSecureInputActive else {
            // Синтетические нажатия при защищённом вводе система не доставляет,
            // а буфер обмена работает. Поэтому текст остаётся в буфере и
            // прежнее содержимое не восстанавливается: человек вставит его
            // своей настоящей клавишей.
            let written = copyForManualPaste(text)
            logger.notice(
                "Paste refused: secure input is active, text left in the clipboard \(written, privacy: .public)")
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
        let item = NSPasteboardItem()
        item.setString(text, forType: .string)
        item.setData(Data(), forType: transientType)
        guard pb.writeObjects([item]) else {
            restoreClipboard(savedItems)
            throw PasteFailure.clipboardWriteFailed
        }

        let writtenChangeCount = pb.changeCount
        defer {
            if pb.changeCount == writtenChangeCount { restoreClipboard(savedItems) }
        }

        let occurrencesBefore = autoSend && target.caretIsUnreliable ? target.occurrences(of: text) : nil
        logger.notice("Pasting \(text.count) chars into \(targetApp?.localizedName ?? "frontmost", privacy: .public)")
        sendCmdV()

        if autoSend {
            try await Task.sleep(nanoseconds: autoSendDelay)
            // Enter отправляет содержимое поля, поэтому он идёт только после
            // подтверждения, что вставка состоялась и поле то же. Любое
            // сомнение отменяет только Enter: ⌘V уже ушёл, и предложить
            // вставить текст вручную значило бы получить его дважды, когда
            // AX-дерево Chromium просто не успело обновиться.
            let landed = try await Self.waitForPaste(
                text, in: target, occurrencesBefore: occurrencesBefore, revision: revision)
            if landed,
                revision == GlobalHotkey.shared.foreignInputRevision,
                target.isCurrent,
                targetApp == nil
                    || NSWorkspace.shared.frontmostApplication?.processIdentifier == targetApp?.processIdentifier,
                !LiveTyper.isSecureInputActive
            {
                sendReturn()
            } else {
                logger.notice("Auto-send skipped: the paste is not confirmed in the same field")
            }
        }

        try await Task.sleep(nanoseconds: pasteSettleDelay)
    }

    /// Ждёт подтверждения вставки, пока поле не отразит текст, человек не
    /// начал печатать сам или не вышел потолок ожидания.
    private static func waitForPaste(
        _ text: String,
        in target: FocusedTextTarget,
        occurrencesBefore: Int?,
        revision: UInt64
    ) async throws -> Bool {
        var waited: UInt64 = 0
        while true {
            if pasteLanded(text, in: target, occurrencesBefore: occurrencesBefore) { return true }
            guard waited < pasteConfirmTimeout,
                revision == GlobalHotkey.shared.foreignInputRevision
            else { return false }
            try await Task.sleep(nanoseconds: pasteConfirmPollInterval)
            waited += pasteConfirmPollInterval
        }
    }

    /// Вставка подтверждена, если курсор сдвинулся ровно на вставленный текст
    /// или, когда курсор не читается, текст стал встречаться в поле на раз
    /// больше, чем до ⌘V.
    private static func pasteLanded(_ text: String, in target: FocusedTextTarget, occurrencesBefore: Int?) -> Bool {
        if target.ownsInsertedText(text) { return true }
        guard let occurrencesBefore, let after = target.occurrences(of: text) else { return false }
        return after > occurrencesBefore
    }

    /// Ждёт, пока целевое приложение станет активным, но не дольше потолка.
    ///
    /// Ожидание факта вместо фиксированной паузы ускоряет обычный случай: на
    /// загруженной машине 150 мс не хватало, и ⌘V уходил в предыдущее окно.
    ///
    /// Истёкший потолок сам по себе вставку не отменяет. Приложение фонового
    /// типа передним планом не становится вовсе, и на нём отказ по таймауту
    /// давал человеку ошибку вместо текста при полностью исправной вставке.
    /// Адресность обеспечивает проверка `target.isCurrent` сразу после
    /// активации: если в фокусе уже не то поле, ⌘V не отправляется.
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
