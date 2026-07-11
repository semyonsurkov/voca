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
    /// Fired when Escape is pressed while `escapeArmed` — cancels dictation.
    var onCancel: (() -> Void)?

    /// True once the CGEvent tap is installed. Stays false when start()
    /// bails out on missing Accessibility trust — callers use this to retry.
    var isRunning: Bool { eventTap != nil }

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

    // While armed, Escape is consumed and fires onCancel (set by
    // DictationModel for the duration of a recording).
    private var _escapeArmed = false
    var escapeArmed: Bool {
        get { lock.withLock { _escapeArmed } }
        set { lock.withLock { _escapeArmed = newValue } }
    }

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "GlobalHotkey")

    // MARK: - Start / Stop

    func start() {
        guard AXIsProcessTrusted() else {
            logger.warning("Accessibility not trusted — hotkey unavailable")
            return
        }
        // Accessibility alone is not sufficient for a session-level key/flags
        // tap — Input Monitoring is a separate TCC grant. Logged explicitly
        // so a "tap installed but never delivers events" failure is
        // diagnosable instead of looking like a code bug.
        if !CGPreflightListenEventAccess() {
            logger.warning("Input Monitoring not granted — tap may install but never deliver events")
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
        // A non-nil tap is not necessarily a healthy one — macOS can install
        // a tap that never actually delivers events (TCC identity edge
        // cases, see GlobalHotkey doc comment). Log the real enabled state
        // instead of trusting tapCreate's return value alone.
        logger.info("GlobalHotkey started (modifier-only=\(self.triggerKeyCode == nil), tapEnabled=\(CGEvent.tapIsEnabled(tap: tap)))")
        startHealthCheck()
    }

    func stop() {
        healthCheckTask?.cancel()
        healthCheckTask = nil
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

    // MARK: - Health check
    //
    // A tap can go silently inert without ever firing
    // .tapDisabledByTimeout/.tapDisabledByUserInput (observed: "GlobalHotkey
    // started" logged, yet not a single keyDown/flagsChanged ever reached
    // handleEvent for the tap's entire lifetime). Poll tapIsEnabled and
    // force a full reinstall when it's found unhealthy — cheaper than
    // debugging a callback that may just never come.
    private var healthCheckTask: Task<Void, Never>?

    private func startHealthCheck() {
        healthCheckTask?.cancel()
        healthCheckTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, let tap = self.eventTap else { return }
                if !CGEvent.tapIsEnabled(tap: tap) {
                    self.logger.warning("GlobalHotkey: tap found disabled by health check — reinstalling")
                    self.stop()
                    self.start()
                    return
                }
            }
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
            let pressedKeyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            if pressedKeyCode == CGKeyCode(kVK_Escape), escapeArmed {
                escapeArmed = false
                Task { @MainActor in self.onCancel?() }
                logger.debug("Hotkey: Escape → CANCEL")
                return nil   // consume — don't leak Esc into the frontmost app
            }
            guard let keyCode = triggerKeyCode else {
                return Unmanaged.passRetained(event)
            }
            let eventKeyCode = pressedKeyCode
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

        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // macOS disables a tap that's slow to respond (or via user
            // action) and never re-enables it on its own — without this the
            // hotkey silently stops responding until the app restarts.
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
                logger.warning("GlobalHotkey: tap disabled (\(String(describing: type))) — re-enabled")
            }
            return Unmanaged.passRetained(event)

        default:
            break
        }
        return Unmanaged.passRetained(event)
    }

    // MARK: - Hotkey configuration

    struct HotkeyConfig: Codable {
        var key: String = ""    // "" = modifier-only mode
        var ctrl: Bool = false
        var meta: Bool = false
        var alt: Bool = false
        var shift: Bool = false

        // Stored JSON may omit fields (e.g. the default value has no
        // meta/shift), so every key decodes as optional with a fallback.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
            ctrl = try c.decodeIfPresent(Bool.self, forKey: .ctrl) ?? false
            meta = try c.decodeIfPresent(Bool.self, forKey: .meta) ?? false
            alt = try c.decodeIfPresent(Bool.self, forKey: .alt) ?? false
            shift = try c.decodeIfPresent(Bool.self, forKey: .shift) ?? false
        }
    }

    /// Parses a stored JSON config and applies it. Invalid JSON keeps
    /// the current (default ⌃⌥ modifier-only) configuration.
    func applyConfigJSON(_ json: String) {
        guard let data = json.data(using: .utf8),
              let config = try? JSONDecoder().decode(HotkeyConfig.self, from: data),
              config.ctrl || config.meta || config.alt || config.shift || !config.key.isEmpty else {
            logger.warning("GlobalHotkey: некорректный или пустой JSON конфига — оставлен дефолт ⌃⌥")
            return
        }
        applyConfig(config)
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
