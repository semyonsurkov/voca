import CoreGraphics
import Carbon
import AppKit
import os

/// Push-to-talk global hotkey using CGEvent tap.
///
/// Supports two modes:
/// - **Modifier-only** (default ⌃⌥): hold modifiers → start, release any → stop.
/// - **Key combo**: press key+modifiers → start, release key (any mod state) → stop.
///
/// Requires Accessibility + Input Monitoring permissions.
/// @unchecked Sendable — all mutable state protected by NSLock; callbacks
/// run on CFRunLoopGetMain() (main thread) so no actor isolation is needed.
final class GlobalHotkey: @unchecked Sendable {
    static let shared = GlobalHotkey()
    private init() {}

    var onKeyDown: (() -> Void)?
    var onKeyUp: (() -> Void)?

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    // Default: ⌃⌥ modifier-only (no triggerKeyCode = modifier-only mode)
    private var modifierFlags: CGEventFlags = [.maskControl, .maskAlternate]
    private var triggerKeyCode: CGKeyCode? = nil

    // NSLock guards isHeld — written from C callback on main thread,
    // read/written from start()/stop() on main thread.
    private let lock = NSLock()
    private var _isHeld = false
    private var isHeld: Bool {
        get { lock.withLock { _isHeld } }
        set { lock.withLock { _isHeld = newValue } }
    }

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "GlobalHotkey")

    // MARK: - Start / Stop

    func start() {
        guard AXIsProcessTrusted() else {
            logger.warning("Accessibility not trusted — hotkey unavailable")
            return
        }
        guard eventTap == nil else { return }

        // Listen to keyDown + keyUp + flagsChanged
        let mask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)

        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            // C callback — runs on CFRunLoopGetMain(), so always on main thread.
            // CGEvent is non-Sendable so we can't use MainActor.assumeIsolated here;
            // isHeld is guarded by NSLock instead.
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passRetained(event) }
                let hotkey = Unmanaged<GlobalHotkey>.fromOpaque(refcon).takeUnretainedValue()
                return hotkey.handleEvent(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )

        guard let tap else {
            logger.error("Failed to create CGEvent tap — check Input Monitoring permission")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        runLoopSource = source
        logger.info("GlobalHotkey started (modifier-only=\(self.triggerKeyCode == nil))")
    }

    func stop() {
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        if isHeld {
            isHeld = false
            Task { @MainActor in self.onKeyUp?() }
        }
    }

    // MARK: - Event handling

    private func handleEvent(
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        // Only examine modifier bits we care about
        let relevantMask: CGEventFlags = [.maskControl, .maskCommand, .maskAlternate, .maskShift]
        let currentFlags = event.flags.intersection(relevantMask)
        let requiredFlags = modifierFlags.intersection(relevantMask)
        let allModsPressed = currentFlags.isSuperset(of: requiredFlags)

        switch type {
        case .flagsChanged:
            if triggerKeyCode == nil {
                // Modifier-only mode: press = start, release any required mod = stop
                if allModsPressed && !isHeld {
                    isHeld = true
                    Task { @MainActor in self.onKeyDown?() }
                    logger.debug("Hotkey: modifier-only START")
                } else if !allModsPressed && isHeld {
                    isHeld = false
                    Task { @MainActor in self.onKeyUp?() }
                    logger.debug("Hotkey: modifier-only STOP")
                }
            } else {
                // Key-combo mode: stop if required modifiers are released while held
                if !allModsPressed && isHeld {
                    isHeld = false
                    Task { @MainActor in self.onKeyUp?() }
                    logger.debug("Hotkey: modifier released while held → STOP")
                }
            }
            return Unmanaged.passRetained(event)

        case .keyDown:
            guard let keyCode = triggerKeyCode else {
                return Unmanaged.passRetained(event)
            }
            let eventKeyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            guard eventKeyCode == keyCode, allModsPressed, !isHeld else {
                return Unmanaged.passRetained(event)
            }
            isHeld = true
            Task { @MainActor in self.onKeyDown?() }
            logger.debug("Hotkey: key-combo START")
            return nil   // consume event

        case .keyUp:
            guard let keyCode = triggerKeyCode else {
                return Unmanaged.passRetained(event)
            }
            let eventKeyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            // Stop on key-up regardless of current modifier state
            guard eventKeyCode == keyCode, isHeld else {
                return Unmanaged.passRetained(event)
            }
            isHeld = false
            Task { @MainActor in self.onKeyUp?() }
            logger.debug("Hotkey: key-combo STOP")
            return nil   // consume event

        default:
            break
        }
        return Unmanaged.passRetained(event)
    }

    // MARK: - Hotkey configuration

    struct HotkeyConfig: Codable {
        var key: String    // "" = modifier-only mode
        var ctrl: Bool
        var meta: Bool
        var alt: Bool
        var shift: Bool
    }

    func applyConfig(_ config: HotkeyConfig) {
        var flags: CGEventFlags = []
        if config.ctrl { flags.insert(.maskControl) }
        if config.meta { flags.insert(.maskCommand) }
        if config.alt { flags.insert(.maskAlternate) }
        if config.shift { flags.insert(.maskShift) }
        modifierFlags = flags
        triggerKeyCode = config.key.isEmpty ? nil : keyCodeForString(config.key)
        logger.info("Hotkey reconfigured: key=\(config.key) ctrl=\(config.ctrl) meta=\(config.meta) alt=\(config.alt)")
    }

    private static let keyCodes: [String: CGKeyCode] = [
        "A": CGKeyCode(kVK_ANSI_A), "B": CGKeyCode(kVK_ANSI_B), "C": CGKeyCode(kVK_ANSI_C),
        "D": CGKeyCode(kVK_ANSI_D), "E": CGKeyCode(kVK_ANSI_E), "F": CGKeyCode(kVK_ANSI_F),
        "G": CGKeyCode(kVK_ANSI_G), "H": CGKeyCode(kVK_ANSI_H), "I": CGKeyCode(kVK_ANSI_I),
        "J": CGKeyCode(kVK_ANSI_J), "K": CGKeyCode(kVK_ANSI_K), "L": CGKeyCode(kVK_ANSI_L),
        "M": CGKeyCode(kVK_ANSI_M), "N": CGKeyCode(kVK_ANSI_N), "O": CGKeyCode(kVK_ANSI_O),
        "P": CGKeyCode(kVK_ANSI_P), "Q": CGKeyCode(kVK_ANSI_Q), "R": CGKeyCode(kVK_ANSI_R),
        "S": CGKeyCode(kVK_ANSI_S), "T": CGKeyCode(kVK_ANSI_T), "U": CGKeyCode(kVK_ANSI_U),
        "V": CGKeyCode(kVK_ANSI_V), "W": CGKeyCode(kVK_ANSI_W), "X": CGKeyCode(kVK_ANSI_X),
        "Y": CGKeyCode(kVK_ANSI_Y), "Z": CGKeyCode(kVK_ANSI_Z),
        "SPACE": CGKeyCode(kVK_Space),
        "F1": CGKeyCode(kVK_F1), "F2": CGKeyCode(kVK_F2), "F3": CGKeyCode(kVK_F3),
        "F4": CGKeyCode(kVK_F4), "F5": CGKeyCode(kVK_F5), "F6": CGKeyCode(kVK_F6),
        "F7": CGKeyCode(kVK_F7), "F8": CGKeyCode(kVK_F8), "F9": CGKeyCode(kVK_F9),
        "F10": CGKeyCode(kVK_F10), "F11": CGKeyCode(kVK_F11), "F12": CGKeyCode(kVK_F12),
    ]

    private func keyCodeForString(_ key: String) -> CGKeyCode? {
        let code = Self.keyCodes[key.uppercased()]
        if code == nil {
            logger.warning("GlobalHotkey: неизвестная клавиша '\(key)' — modifier-only режим")
        }
        return code
    }
}
