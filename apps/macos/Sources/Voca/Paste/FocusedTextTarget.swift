import AppKit
import os

@MainActor
struct FocusedTextTarget {
    let processIdentifier: pid_t
    private let element: AXUIElement
    private let initialSelection: CFRange?
    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "TextTarget")

    static func capture(in app: NSRunningApplication?) -> Self? {
        guard let app, !app.isTerminated else {
            logger.notice("Target capture: no running app to capture from")
            return nil
        }
        guard let element = focusedElement(in: app.processIdentifier) else {
            logger.notice("Target capture: \(app.localizedName ?? "app", privacy: .public) has no focused element")
            return nil
        }
        let range = selection(in: element)
        logger.debug(
            "Target captured in \(app.localizedName ?? "app", privacy: .public), selection \(range?.location ?? -1)+\(range?.length ?? -1)"
        )
        return Self(processIdentifier: app.processIdentifier, element: element, initialSelection: range)
    }

    var isCurrent: Bool {
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard frontmost == processIdentifier else {
            Self.logger.debug(
                "Target check: frontmost pid \(frontmost ?? -1) differs from captured \(processIdentifier)")
            return false
        }
        guard let focused = Self.focusedElement(in: processIdentifier) else {
            Self.logger.debug("Target check: focus lost in the captured app")
            return false
        }
        let same = CFEqual(element, focused)
        if !same { Self.logger.debug("Target check: focus moved to another element") }
        return same
    }

    /// Поле принимает текст, если у элемента читается положение курсора и
    /// это текстовое поле по роли или по изменяемому значению. Одного курсора
    /// мало: у списков Finder он тоже читается, а ⌘V туда вставляет файл.
    /// Одного изменяемого значения тоже мало: Terminal и Ghostty отдают
    /// `AXTextArea` с неизменяемым значением, хотя ввод принимают.
    var acceptsText: Bool {
        guard initialSelection != nil else { return false }
        if let role = Self.role(of: element), Self.textRoles.contains(role) { return true }
        var settable: DarwinBoolean = false
        let status = AXUIElementIsAttributeSettable(element, kAXValueAttribute as CFString, &settable)
        return status == .success && settable.boolValue
    }

    private static let textRoles: Set<String> = [
        kAXTextFieldRole as String,
        kAXTextAreaRole as String,
        kAXComboBoxRole as String,
    ]

    private static func role(of element: AXUIElement) -> String? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXRoleAttribute as CFString, &value) == .success else {
            return nil
        }
        return value as? String
    }

    var hasOriginalSelection: Bool {
        guard isCurrent else { return false }
        guard let initialSelection, let current = Self.selection(in: element) else {
            Self.logger.debug("Target check: selection unreadable")
            return false
        }
        let same = initialSelection.location == current.location && initialSelection.length == current.length
        if !same {
            Self.logger.debug(
                "Target check: caret moved from \(initialSelection.location)+\(initialSelection.length) to \(current.location)+\(current.length)"
            )
        }
        return same
    }

    func ownsInsertedText(_ text: String) -> Bool {
        guard isCurrent, let initialSelection, let selection = Self.selection(in: element),
            selection.length == 0,
            selection.location == initialSelection.location + text.utf16.count
        else { return false }
        guard !text.isEmpty else { return initialSelection.length == 0 }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success,
            let content = value as? String
        else { return false }
        let utf16 = Array(content.utf16)
        let start = initialSelection.location
        let end = start + text.utf16.count
        guard start >= 0, end <= utf16.count else { return false }
        return Array(utf16[start..<end]) == Array(text.utf16)
    }

    /// Курсор не читается по-настоящему: Ghostty всегда отдаёт позицию 0+0,
    /// и подтвердить вставку его сдвигом нельзя.
    var caretIsUnreliable: Bool {
        initialSelection.map { $0.location == 0 && $0.length == 0 } ?? true
    }

    /// Сколько раз текст встречается в хвосте значения поля, если сравнивать
    /// только буквы и цифры. Нужен для подтверждения вставки там, где курсор
    /// не читается: TUI вроде opencode и Claude Code переносят длинные строки
    /// и обводят поле рамкой прямо в значении. Разбирается только хвост,
    /// потому что у терминала значение охватывает весь экран, а разбор идёт
    /// на главном акторе рядом с перехватчиком клавиш. Короткий текст вроде
    /// «да» даёт `nil`: его вхождение легко принести выводу программы, и
    /// Enter по такому признаку ушёл бы без вставки.
    func occurrences(of text: String) -> Int? {
        let needle = Self.lettersAndDigits(text)
        guard needle.unicodeScalars.count >= Self.minLettersForOccurrenceCheck else { return nil }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success,
            let content = value as? String
        else { return nil }
        let window = max(Self.minOccurrenceWindow, Self.occurrenceWindowPerChar * text.utf16.count)
        let tail = String(decoding: content.utf16.suffix(window), as: UTF16.self)
        return Self.lettersAndDigits(tail).components(separatedBy: needle).count - 1
    }

    private static let minLettersForOccurrenceCheck = 6
    private static let minOccurrenceWindow = 4096
    private static let occurrenceWindowPerChar = 8

    private static func lettersAndDigits(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter(CharacterSet.alphanumerics.contains)))
    }

    private static func selection(in element: AXUIElement) -> CFRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
            let value, CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range) else { return nil }
        return range
    }

    /// Потолок ожидания ответа от чужого приложения.
    ///
    /// По умолчанию Accessibility ждёт ответа секундами, а все обращения здесь
    /// синхронны и идут на главном акторе, где висит и перехватчик горячих
    /// клавиш. Зависшее целевое приложение подвешивало бы вместе с собой
    /// разбор событий, после чего система отключает перехватчик по таймауту.
    private static let messagingTimeout: Float = 0.1

    private static func focusedElement(in processIdentifier: pid_t) -> AXUIElement? {
        let application = AXUIElementCreateApplication(processIdentifier)
        AXUIElementSetMessagingTimeout(application, messagingTimeout)
        enableManualAccessibility(application)
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &value) == .success,
            let value, CFGetTypeID(value) == AXUIElementGetTypeID()
        else { return nil }
        return (value as! AXUIElement)
    }

    /// Просит приложение включить дерево доступности заранее, до диктовки.
    ///
    /// Chromium строит дерево не мгновенно, поэтому запрос в момент захвата
    /// цели опаздывает: первая диктовка в таком приложении заканчивалась
    /// отказом вставки, а работала только вторая.
    static func prepareAccessibility(for app: NSRunningApplication?) {
        guard let app, !app.isTerminated else { return }
        let element = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(element, messagingTimeout)
        enableManualAccessibility(element)
    }

    /// Приложения на Chromium (Electron) держат дерево доступности выключенным,
    /// пока вспомогательный клиент не попросит его включить этим атрибутом.
    /// Без запроса такое приложение не отдаёт сфокусированный элемент вовсе,
    /// и диктовка в Claude, VS Code или Slack заканчивалась отказом вставки:
    /// текст оставался только в истории.
    ///
    /// Атрибут ставится один раз на процесс: повторные запросы стоят обмена
    /// сообщениями с чужим приложением на каждой диктовке.
    private static func enableManualAccessibility(_ application: AXUIElement) {
        var pid: pid_t = 0
        guard AXUIElementGetPid(application, &pid) == .success else { return }
        guard !manualAccessibilityRequested.contains(pid) else { return }
        manualAccessibilityRequested.insert(pid)
        AXUIElementSetAttributeValue(application, "AXManualAccessibility" as CFString, kCFBooleanTrue)
    }

    private static var manualAccessibilityRequested: Set<pid_t> = []
}
