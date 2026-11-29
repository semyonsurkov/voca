import AppKit
import Carbon
import SwiftUI

/// Which hotkey a `HotkeyRecorder` edits. Dictation is push-to-talk (allows a
/// modifier-only combo with left/right side); history is a deliberate key
/// combo that toggles the history window, and defaults to disabled.
enum HotkeyBinding {
    case dictation
    case history
    case pasteLast

    var allowsModifierOnly: Bool { self == .dictation }

    var defaultJSON: String {
        switch self {
        case .dictation: return Preferences.defaultRecordingHotkey
        case .history: return ""
        case .pasteLast: return Preferences.defaultPasteLastHotkey
        }
    }

    @MainActor
    func load() -> String {
        switch self {
        case .dictation: return Preferences.shared.recordingHotkey
        case .history: return Preferences.shared.historyHotkey
        case .pasteLast: return Preferences.shared.pasteLastHotkey
        }
    }

    @MainActor
    func save(_ json: String) {
        switch self {
        case .dictation: Preferences.shared.recordingHotkey = json
        case .history: Preferences.shared.historyHotkey = json
        case .pasteLast: Preferences.shared.pasteLastHotkey = json
        }
    }

    @MainActor
    func apply(_ json: String) {
        switch self {
        case .dictation: GlobalHotkey.shared.applyConfigJSON(json)
        case .history: GlobalHotkey.shared.applyHistoryConfigJSON(json)
        case .pasteLast: GlobalHotkey.shared.applyPasteLastConfigJSON(json)
        }
    }
}

/// Self-contained hotkey capture control. Shows the current combo; on tap,
/// arms a local `NSEvent` monitor and captures the next key/modifier
/// combination, applying it to `GlobalHotkey` live (no restart needed) and
/// persisting it via the chosen `HotkeyBinding`.
struct HotkeyRecorder: View {
    let binding: HotkeyBinding

    @State private var config: GlobalHotkey.HotkeyConfig
    @State private var isRecording = false
    @State private var pendingModifiers: NSEvent.ModifierFlags = []
    @State private var pendingKeyCodes: Set<UInt16> = []
    @State private var monitor: Any?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(binding: HotkeyBinding = .dictation) {
        self.binding = binding
        _config = State(initialValue: Self.decode(binding.load()) ?? Self.emptyConfig)
    }

    var body: some View {
        HStack(spacing: 8) {
            if isRecording {
                Text("Нажмите клавишу…")
                    .font(.system(.body, design: .monospaced, weight: .medium))
                    .foregroundStyle(VocaTheme.accent)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 6)
                    .background(VocaTheme.accent.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
                Text("Esc — отмена").font(.caption).foregroundStyle(.secondary)
            } else {
                ForEach(Array(comboParts.enumerated()), id: \.offset) { index, part in
                    if index > 0 {
                        Text("+").foregroundStyle(.secondary)
                    }
                    keyCap(part)
                }
                if let hint = modeHint {
                    Spacer(minLength: 4)
                    Text(hint).font(.caption).foregroundStyle(.secondary)
                }
            }

            Spacer()

            Button(isRecording ? "Отмена" : "Изменить") {
                isRecording ? stopRecording() : startRecording()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            if !isRecording {
                Button("Сбросить") { reset() }
                    .buttonStyle(.borderless)
                    .controlSize(.small)
                    .foregroundStyle(.secondary)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: isRecording)
        .onDisappear { stopRecording() }
    }

    // MARK: - Display

    private var hasModifier: Bool { config.ctrl || config.meta || config.alt || config.shift || config.fn }

    private var comboParts: [String] {
        guard hasModifier || !config.key.isEmpty else { return ["Не задано"] }
        let sideWord = config.side == "right" ? "Правый " : config.side == "left" ? "Левый " : ""
        var parts: [String] = []
        if config.ctrl { parts.append("⌃ \(sideWord)Control") }
        if config.meta { parts.append("⌘ \(sideWord)Command") }
        if config.alt { parts.append("⌥ \(sideWord)Option") }
        if config.shift { parts.append("⇧ \(sideWord)Shift") }
        if config.fn { parts.append("fn 🌐") }
        if !config.key.isEmpty { parts.append(config.key) }
        return parts
    }

    private var modeHint: String? {
        guard hasModifier || !config.key.isEmpty else { return nil }
        return config.key.isEmpty ? "Удерживание" : "Нажатие"
    }

    private func keyCap(_ text: String) -> some View {
        Text(text)
            .font(.system(.body, design: .monospaced, weight: .medium))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.quaternary, in: RoundedRectangle(cornerRadius: 6))
            .overlay { RoundedRectangle(cornerRadius: 6).stroke(VocaTheme.border) }
    }

    // MARK: - Capture

    private func startRecording() {
        isRecording = true
        pendingModifiers = []
        pendingKeyCodes = []
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            handle(event)
        }
    }

    private func stopRecording() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
        isRecording = false
        pendingModifiers = []
        pendingKeyCodes = []
    }

    /// Returns nil to consume the event (keep it from leaking into the
    /// Settings window), or the event itself to pass it through unchanged.
    private func handle(_ event: NSEvent) -> NSEvent? {
        switch event.type {
        case .keyDown:
            if event.keyCode == UInt16(kVK_Escape) {
                stopRecording()
                return nil
            }
            let mods = event.modifierFlags.intersection([.control, .command, .option, .shift])
            // Require at least one modifier — reject bare-key combos.
            guard !mods.isEmpty, let label = Self.keyLabel(for: event.keyCode) else {
                return nil
            }
            // Key combos are matched side-agnostically, so side stays "any".
            commit(
                CapturedHotkey(
                    key: label,
                    ctrl: mods.contains(.control),
                    meta: mods.contains(.command),
                    alt: mods.contains(.option),
                    shift: mods.contains(.shift),
                    fn: false,
                    side: "any"
                ))
            return nil

        case .flagsChanged:
            // .function здесь только от самой клавиши Fn: стрелки и F-клавиши
            // несут этот флаг в keyDown, а не в flagsChanged.
            let mods = event.modifierFlags.intersection([.control, .command, .option, .shift, .function])
            if !mods.isEmpty {
                pendingModifiers.formUnion(mods)
                pendingKeyCodes.insert(event.keyCode)
            } else if !pendingModifiers.isEmpty {
                // All modifiers released with no key pressed — modifier-only combo.
                guard binding.allowsModifierOnly else {
                    // History needs a real key; ignore a bare modifier release.
                    pendingModifiers = []
                    pendingKeyCodes = []
                    return event
                }
                commit(
                    CapturedHotkey(
                        key: "",
                        ctrl: pendingModifiers.contains(.control),
                        meta: pendingModifiers.contains(.command),
                        alt: pendingModifiers.contains(.option),
                        shift: pendingModifiers.contains(.shift),
                        fn: pendingModifiers.contains(.function),
                        // У Fn нет боковых вариантов, а боковое сравнение битов
                        // её не видит и сработало бы от одного левого ⌃.
                        side: pendingModifiers.contains(.function) ? "any" : side(from: pendingKeyCodes)
                    ))
            }
            return event

        default:
            return event
        }
    }

    /// Right side only if every captured modifier key is a right-hand key,
    /// left only if all are left-hand; mixed or unknown falls back to "any".
    private func side(from keyCodes: Set<UInt16>) -> String {
        let modKeys = keyCodes.filter { Self.rightKeyCodes.contains($0) || Self.leftKeyCodes.contains($0) }
        guard !modKeys.isEmpty else { return "any" }
        if modKeys.allSatisfy({ Self.rightKeyCodes.contains($0) }) { return "right" }
        if modKeys.allSatisfy({ Self.leftKeyCodes.contains($0) }) { return "left" }
        return "any"
    }

    private func commit(_ captured: CapturedHotkey) {
        guard let data = try? JSONEncoder().encode(captured),
            let json = String(data: data, encoding: .utf8)
        else { return }
        binding.save(json)
        binding.apply(json)
        // GlobalHotkey.HotkeyConfig only has a decoding initializer — round
        // trip through the JSON we just wrote instead of constructing it directly.
        config = Self.decode(json) ?? Self.emptyConfig
        stopRecording()
    }

    private func reset() {
        let json = binding.defaultJSON
        binding.save(json)
        binding.apply(json)
        config = Self.decode(json) ?? Self.emptyConfig
    }

    // MARK: - Loading current config

    /// All-empty config used when stored JSON is missing/blank (history's
    /// disabled state). `HotkeyConfig` decodes every field optionally, so "{}"
    /// always succeeds; the fallback keeps that assumption from crashing.
    private static var emptyConfig: GlobalHotkey.HotkeyConfig {
        decode("{}") ?? GlobalHotkey.HotkeyConfig()
    }

    private static func decode(_ json: String) -> GlobalHotkey.HotkeyConfig? {
        guard let data = json.data(using: .utf8) else { return nil }
        return try? JSONDecoder().decode(GlobalHotkey.HotkeyConfig.self, from: data)
    }

    // MARK: - Modifier side keycodes

    private static let rightKeyCodes: Set<UInt16> = [54, 60, 61, 62]  // ⌘ ⇧ ⌥ ⌃ (right)
    private static let leftKeyCodes: Set<UInt16> = [55, 56, 58, 59]  // ⌘ ⇧ ⌥ ⌃ (left)

    // MARK: - Key code → label (mirrors GlobalHotkey's supported key set)

    private static let keyLabels: [UInt16: String] = [
        UInt16(kVK_ANSI_A): "A", UInt16(kVK_ANSI_B): "B", UInt16(kVK_ANSI_C): "C",
        UInt16(kVK_ANSI_D): "D", UInt16(kVK_ANSI_E): "E", UInt16(kVK_ANSI_F): "F",
        UInt16(kVK_ANSI_G): "G", UInt16(kVK_ANSI_H): "H", UInt16(kVK_ANSI_I): "I",
        UInt16(kVK_ANSI_J): "J", UInt16(kVK_ANSI_K): "K", UInt16(kVK_ANSI_L): "L",
        UInt16(kVK_ANSI_M): "M", UInt16(kVK_ANSI_N): "N", UInt16(kVK_ANSI_O): "O",
        UInt16(kVK_ANSI_P): "P", UInt16(kVK_ANSI_Q): "Q", UInt16(kVK_ANSI_R): "R",
        UInt16(kVK_ANSI_S): "S", UInt16(kVK_ANSI_T): "T", UInt16(kVK_ANSI_U): "U",
        UInt16(kVK_ANSI_V): "V", UInt16(kVK_ANSI_W): "W", UInt16(kVK_ANSI_X): "X",
        UInt16(kVK_ANSI_Y): "Y", UInt16(kVK_ANSI_Z): "Z",
        UInt16(kVK_Space): "SPACE",
        UInt16(kVK_F1): "F1", UInt16(kVK_F2): "F2", UInt16(kVK_F3): "F3",
        UInt16(kVK_F4): "F4", UInt16(kVK_F5): "F5", UInt16(kVK_F6): "F6",
        UInt16(kVK_F7): "F7", UInt16(kVK_F8): "F8", UInt16(kVK_F9): "F9",
        UInt16(kVK_F10): "F10", UInt16(kVK_F11): "F11", UInt16(kVK_F12): "F12",
    ]

    private static func keyLabel(for keyCode: UInt16) -> String? {
        keyLabels[keyCode]
    }
}

/// Plain-Encodable mirror of `GlobalHotkey.HotkeyConfig` — that type only
/// defines a decoding initializer (no memberwise init), so capturing a new
/// combo here builds JSON through this local type instead.
private struct CapturedHotkey: Encodable {
    var key: String
    var ctrl: Bool
    var meta: Bool
    var alt: Bool
    var shift: Bool
    var fn: Bool
    var side: String
}
