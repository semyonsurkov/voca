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
        logger.debug("Target captured in \(app.localizedName ?? "app", privacy: .public), selection \(range?.location ?? -1)+\(range?.length ?? -1)")
        return Self(processIdentifier: app.processIdentifier, element: element, initialSelection: range)
    }

    var isCurrent: Bool {
        let frontmost = NSWorkspace.shared.frontmostApplication?.processIdentifier
        guard frontmost == processIdentifier else {
            Self.logger.debug("Target check: frontmost pid \(frontmost ?? -1) differs from captured \(processIdentifier)")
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

    var hasOriginalSelection: Bool {
        guard isCurrent else { return false }
        guard let initialSelection, let current = Self.selection(in: element) else {
            Self.logger.debug("Target check: selection unreadable")
            return false
        }
        let same = initialSelection.location == current.location && initialSelection.length == current.length
        if !same {
            Self.logger.debug("Target check: caret moved from \(initialSelection.location)+\(initialSelection.length) to \(current.location)+\(current.length)")
        }
        return same
    }

    func ownsInsertedText(_ text: String) -> Bool {
        guard isCurrent, let initialSelection, let selection = Self.selection(in: element),
              selection.length == 0,
              selection.location == initialSelection.location + text.utf16.count else { return false }
        guard !text.isEmpty else { return initialSelection.length == 0 }
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXValueAttribute as CFString, &value) == .success,
              let content = value as? String else { return false }
        let utf16 = Array(content.utf16)
        let start = initialSelection.location
        let end = start + text.utf16.count
        guard start >= 0, end <= utf16.count else { return false }
        return Array(utf16[start..<end]) == Array(text.utf16)
    }

    private static func selection(in element: AXUIElement) -> CFRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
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
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(application, kAXFocusedUIElementAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXUIElementGetTypeID() else { return nil }
        return (value as! AXUIElement)
    }
}
