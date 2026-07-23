import AppKit
import Carbon

/// Inserts text into the active app via synthetic ⌘V.
/// Port of apps/desktop/src-tauri/src/paste.rs
/// Requires Accessibility permission (AXIsProcessTrusted).
@MainActor
enum TextPaster {
    private static let restoreDelay: UInt64 = 250_000_000  // 250ms

    /// Pastes `text` into the previously focused app.
    /// - Parameters:
    ///   - text: The string to paste.
    ///   - autoSend: If true, sends a Return keystroke after pasting.
    ///   - targetApp: The NSRunningApplication to activate before pasting.
    static func paste(
        text: String,
        autoSend: Bool = false,
        into targetApp: NSRunningApplication? = nil
    ) async {
        // Save clipboard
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

        // Place our text
        pb.clearContents()
        pb.setString(text, forType: .string)

        // Activate target application and give it time to receive focus.
        // Skip both when it's already frontmost — common case, saves 150ms.
        if let app = targetApp,
           NSWorkspace.shared.frontmostApplication?.processIdentifier != app.processIdentifier {
            app.activate(options: [])
            try? await Task.sleep(nanoseconds: 150_000_000)  // 150ms settle
        }

        // Synthesize ⌘V
        sendCmdV()

        // Optionally send Return
        if autoSend {
            try? await Task.sleep(nanoseconds: 80_000_000)  // 80ms
            sendReturn()
        }

        // Restore clipboard after a delay
        Task {
            try? await Task.sleep(nanoseconds: restoreDelay)
            if let items = savedItems, !items.isEmpty {
                pb.clearContents()
                pb.writeObjects(items)
            }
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
