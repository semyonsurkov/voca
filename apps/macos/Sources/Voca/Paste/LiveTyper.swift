import Carbon
import os
import CoreGraphics

/// Types text into the focused field via synthetic keyboard events, and
/// incrementally reconciles a growing/revised transcript with what was already
/// typed: only the span that actually changed is rewritten, so a correction in
/// the middle of a sentence doesn't retype everything after it.
///
/// Requires Accessibility (same grant as the ⌘V paste path).
enum LiveTyper {
    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "LiveTyper")

    /// Stamped onto every event this typer posts so the global event tap can
    /// tell our own keystrokes from the user's and not mistake them for
    /// someone editing the field mid-dictation.
    static let eventSignature: Int64 = 0x564F_4341  // "VOCA"

    // Created per call: CGEventSource is not Sendable, so it cannot be a
    // shared static under strict concurrency (same approach as TextPaster).
    private static var source: CGEventSource? { CGEventSource(stateID: .hidSystemState) }

    /// True when macOS secure input is active (a password field has focus).
    /// Synthetic events are dropped in that mode, so live typing must not run.
    static var isSecureInputActive: Bool { IsSecureEventInputEnabled() }

    /// Reconcile the field to `next`, given it currently holds `previous` and
    /// the caret sits at its end. Returns `next` so the caller can track state.
    @discardableResult
    /// Сколько символов придётся тронуть, чтобы превратить `previous` в
    /// `next`: удаляемый хвост плюс вставляемый кусок. Считается тем же
    /// способом, что и сама правка, чтобы решение о её размере принималось по
    /// фактическому объёму, а не по разнице длин.
    static func editDistanceBudget(previous: String, to next: String) -> Int {
        guard previous != next else { return 0 }
        let old = Array(previous)
        let new = Array(next)

        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }

        var suffix = 0
        while suffix < old.count - prefix,
              suffix < new.count - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
            suffix += 1
        }

        let removed = old.count - prefix - suffix
        let inserted = new.count - prefix - suffix
        return max(0, removed) + max(0, inserted)
    }

    static func reconcile(previous: String, to next: String) -> String {
        guard previous != next else { return next }
        let old = Array(previous)
        let new = Array(next)

        var prefix = 0
        while prefix < old.count, prefix < new.count, old[prefix] == new[prefix] { prefix += 1 }

        // Longest common suffix, never overlapping the shared prefix.
        var suffix = 0
        while suffix < old.count - prefix,
              suffix < new.count - prefix,
              old[old.count - 1 - suffix] == new[new.count - 1 - suffix] {
            suffix += 1
        }

        let removed = old.count - prefix - suffix
        let inserted = String(new[prefix..<(new.count - suffix)])
        guard removed > 0 || !inserted.isEmpty else { return next }

        // Step over the untouched tail, rewrite the changed span, then put the
        // caret back where it was — the tail itself is never retyped.
        moveLeft(suffix)
        deleteBackward(removed)
        insert(inserted)
        moveRight(suffix)
        return next
    }

    /// Insert a Unicode string as if typed — works for any script (Cyrillic
    /// included) without per-key virtual keycodes.
    @discardableResult
    static func insert(_ string: String) -> Bool {
        guard !string.isEmpty,
              let source,
              let down = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: true),
              let up = CGEvent(keyboardEventSource: source, virtualKey: 0, keyDown: false)
        else { return false }
        logger.notice("Typing \(string.count) chars")
        let utf16 = Array(string.utf16)
        utf16.withUnsafeBufferPointer { buf in
            down.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: buf.baseAddress)
            up.keyboardSetUnicodeString(stringLength: buf.count, unicodeString: buf.baseAddress)
        }
        post(down, up)
        return true
    }

    /// Send `count` backspaces.
    static func deleteBackward(_ count: Int) {
        tap(key: CGKeyCode(kVK_Delete), times: count)
    }

    /// Send a Return key press (for auto-send).
    static func sendReturn() {
        tap(key: CGKeyCode(kVK_Return), times: 1)
    }

    private static func moveLeft(_ count: Int) {
        tap(key: CGKeyCode(kVK_LeftArrow), times: count)
    }

    private static func moveRight(_ count: Int) {
        tap(key: CGKeyCode(kVK_RightArrow), times: count)
    }

    private static func tap(key: CGKeyCode, times: Int) {
        guard times > 0, let source else { return }
        for _ in 0..<times {
            guard let down = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: key, keyDown: false)
            else { continue }
            post(down, up)
        }
    }

    private static func post(_ down: CGEvent, _ up: CGEvent) {
        // Перехватчик горячей клавиши должен знать, что дальше идёт наш ввод:
        // система снимет удерживаемые модификаторы своим событием, и без этого
        // предупреждения оно выглядит как отпускание клавиш человеком.
        down.flags = []
        up.flags = []
        GlobalHotkey.shared.beginSyntheticInput()
        down.setIntegerValueField(.eventSourceUserData, value: eventSignature)
        up.setIntegerValueField(.eventSourceUserData, value: eventSignature)
        down.post(tap: .cgAnnotatedSessionEventTap)
        up.post(tap: .cgAnnotatedSessionEventTap)
    }
}
