import AppKit
import SwiftUI

// MARK: - Panel sizes per state

private enum FlowBarSize {
    static let compact = NSSize(width: 208, height: 40)
    static let idle = compact
    static let recording = compact
    static let transcribing = compact
}

// MARK: - NSPanel

/// Floating pill panel — always visible on top of all windows and Spaces.
/// Wispr Flow style: compact in idle, expands during recording/transcribing.
/// NSVisualEffectView (.hudWindow, behindWindow) gives true frosted-glass blur.
@MainActor
final class FlowBarPanel: NSPanel, NSWindowDelegate {
    static let shared = FlowBarPanel()

    private var hostingView: NSHostingView<FlowBarView>?

    private static let capsuleRadius: CGFloat = FlowBarSize.idle.height / 2

    private init() {
        super.init(
            contentRect: NSRect(origin: .zero, size: FlowBarSize.idle),
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .floating
        isOpaque = false
        backgroundColor = .clear
        // Dark HUD regardless of system theme — SwiftUI's .colorScheme
        // doesn't reach the AppKit NSVisualEffectView material
        appearance = NSAppearance(named: .darkAqua)
        hasShadow = true
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        hidesOnDeactivate = false
        isMovableByWindowBackground = true
        delegate = self
    }

    func configure(dictation: DictationModel) {
        // NSVisualEffectView — real behind-window blur (dark HUD style)
        let blur = NSVisualEffectView()
        blur.material = .hudWindow
        blur.blendingMode = .behindWindow
        blur.state = .active
        blur.wantsLayer = true
        blur.layer?.cornerRadius = Self.capsuleRadius
        blur.layer?.masksToBounds = true

        // SwiftUI content — background: clear (NSVisualEffectView handles fill)
        let hosting = NSHostingView(
            rootView: FlowBarView(dictation: dictation)
        )
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = .clear
        hosting.autoresizingMask = [.width, .height]

        blur.addSubview(hosting)
        contentView = blur
        hostingView = hosting

        restorePosition()
    }

    func show() {
        guard !isVisible else { return }
        makeKeyAndOrderFront(nil)
    }

    func hide() {
        orderOut(nil)
    }

    // MARK: - NSWindowDelegate — save position on user drag

    func windowDidMove(_ notification: Notification) {
        savePosition()
    }

    // MARK: - Position persistence (stores center-X so resize doesn't drift)

    private func restorePosition() {
        let stored = Preferences.shared.recordingOverlayPosition
        if let data = stored.data(using: .utf8),
            let pos = try? JSONDecoder().decode(OverlayPosition.self, from: data),
            let cx = pos.centerX, let y = pos.y,
            let screen = NSScreen.main, screen.visibleFrame.contains(NSPoint(x: cx, y: y))
        {
            setFrameOrigin(NSPoint(x: cx - frame.width / 2, y: y))
        } else {
            // No saved position, or it falls outside the current screen
            // (e.g. saved on a different monitor/resolution) — the panel
            // would otherwise render off-screen and look like it vanished.
            placeAtBottomCenter()
        }
    }

    private func placeAtBottomCenter() {
        guard let screen = NSScreen.main else { return }
        let work = screen.visibleFrame
        setFrameOrigin(
            NSPoint(
                x: work.midX - frame.width / 2,
                y: work.minY + 24
            ))
    }

    func savePosition() {
        let data = try? JSONEncoder().encode(OverlayPosition(centerX: frame.midX, y: frame.minY))
        if let data, let str = String(data: data, encoding: .utf8) {
            Preferences.shared.recordingOverlayPosition = str
        }
    }

    private struct OverlayPosition: Codable {
        var centerX: CGFloat?
        var y: CGFloat?
    }
}

// MARK: - SwiftUI content (no background — NSVisualEffectView handles it)

struct FlowBarView: View {
    @AppStorage("recording_hotkey") private var recordingHotkey = Preferences.defaultRecordingHotkey
    let dictation: DictationModel

    @ObservedObject private var streaming = StreamingTranscriber.shared
    @Environment(\.openSettings) private var openSettings
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        pillContent
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 40, maxHeight: 40)
            // The flow bar is a dark HUD in both themes (Wispr style) —
            // it floats above arbitrary content, so it never goes light
            .colorScheme(.dark)
            .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionStandard), value: dictation.state)
    }

    @ViewBuilder
    private var pillContent: some View {
        switch dictation.state {
        case .idle, .done, .copied, .error:
            idleView
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
        case .recording:
            recordingView
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
        case .transcribing:
            transcribingView
                .transition(.opacity.combined(with: .scale(scale: 0.95)))
        }
    }

    // MARK: - Idle — dedicated record button; pill body drags, gear opens settings

    @State private var recordHovered = false
    @State private var gearHovered = false
    @State private var historyHovered = false
    @State private var recordingHovered = false

    private var idleView: some View {
        HStack(spacing: VocaTheme.space1) {
            // Dedicated record button — only this starts dictation, so clicking
            // or dragging the pill body no longer records by accident.
            Button {
                Task { await dictation.startRecording() }
            } label: {
                idleStatusIcon
                    .frame(width: 30, height: 30)
                    .background(recordHovered ? VocaTheme.hudHoverFill : .clear, in: Circle())
                    .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: recordHovered)
            }
            .buttonStyle(.plain)
            .onHover { recordHovered = $0 }
            .help(idleHelp)
            .accessibilityLabel("Начать запись")

            // Static label — not a button, so it acts as the window drag handle.
            Text(idleStatusTitle)
                .font(VocaTheme.fontBodyMedium)
                .foregroundStyle(VocaTheme.hudTextMuted)

            Spacer(minLength: 0)

            // Quick history toggle — same path as the history hotkey.
            Button {
                NotificationCenter.default.post(name: .vocaToggleHistory, object: nil)
            } label: {
                Image(systemName: "clock.arrow.circlepath")
                    .font(VocaTheme.fontCaptionMedium)
                    .foregroundStyle(historyHovered ? VocaTheme.hudIcon : VocaTheme.hudIconMuted)
                    .frame(width: 26, height: 26)
                    .background(historyHovered ? VocaTheme.hudHoverFill : .clear, in: Circle())
                    .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: historyHovered)
            }
            .buttonStyle(.plain)
            .onHover { historyHovered = $0 }
            .help("История")
            .accessibilityLabel("Открыть историю")

            Button {
                // showSettingsWindow: selector is dead on macOS 14+ —
                // the openSettings environment action is the supported way
                openWindow(id: "main")
                NSApp.activateShowingWindow()
                openSettings()
            } label: {
                Image(systemName: "gearshape")
                    .font(VocaTheme.fontCaptionMedium)
                    .foregroundStyle(gearHovered ? VocaTheme.hudIcon : VocaTheme.hudIconMuted)
                    .frame(width: 26, height: 26)
                    .background(gearHovered ? VocaTheme.hudHoverFill : .clear, in: Circle())
                    .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: gearHovered)
            }
            .buttonStyle(.plain)
            .onHover { gearHovered = $0 }
            .help("Настройки")
            .accessibilityLabel("Открыть настройки")
        }
    }

    @ViewBuilder
    private var idleStatusIcon: some View {
        switch dictation.state {
        case .done:
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(VocaTheme.success)
        case .copied:
            Image(systemName: "doc.on.clipboard.fill")
                .font(.system(size: 18))
                .foregroundStyle(VocaTheme.accent)
        case .error:
            Image(systemName: "exclamationmark.circle.fill")
                .font(.system(size: 20))
                .foregroundStyle(VocaTheme.error)
        default:
            VocaLogo(size: 22)
        }
    }

    private var idleStatusTitle: String {
        switch dictation.state {
        case .done: return "Готово"
        case .copied: return "Вставьте ⌘V"
        case .error: return "Ошибка"
        default: return "Voca"
        }
    }

    private var idleHelp: String {
        if case .error(let message) = dictation.state { return message }
        if case .copied = dictation.state { return "Текст скопирован, вставьте ⌘V" }
        return "Нажмите для записи"
    }

    // MARK: - Recording — waveform + timer + stop

    // The whole pill is one stop button — no need to aim at the small circle.
    // The red circle stays as the visual anchor.
    private var recordingView: some View {
        Button {
            Task { await dictation.stopRecording() }
        } label: {
            HStack(spacing: 6) {
                Image(systemName: "mic.fill")
                    .font(VocaTheme.fontCaption)
                    .foregroundStyle(VocaTheme.accent)
                    .symbolEffect(.pulse, isActive: true)

                // Live text goes straight into the focused field, so the pill
                // keeps its compact waveform + timer.
                WaveformView(level: max(dictation.rmsLevel, streaming.rmsLevel), isActive: true)
                    .frame(width: 32, height: 16)

                Text(dictation.timerDisplay)
                    .font(.system(size: 12, weight: .medium, design: .monospaced))
                    .foregroundStyle(VocaTheme.hudText)
                    .frame(width: 32, alignment: .leading)

                Spacer(minLength: 0)

                stopCircle
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { recordingHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: recordingHovered)
        .help("Клик или \(GlobalHotkey.HotkeyConfig.label(forJSON: recordingHotkey)) останавливает, Esc отменяет")
    }

    // MARK: - Transcribing

    private var transcribingView: some View {
        HStack(spacing: 7) {
            ProgressView()
                .scaleEffect(0.6)
                .frame(width: 14, height: 14)
                .colorScheme(.dark)
            Text("Распознаю…")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(VocaTheme.hudText)
        }
    }

    // MARK: - Stop anchor (whole pill is the button)

    private var stopCircle: some View {
        Image(systemName: "stop.fill")
            .font(.system(size: 9, weight: .bold))
            .foregroundStyle(VocaTheme.textOnAccent)
            .frame(width: 22, height: 22)
            .background(Circle().fill(VocaTheme.recording.opacity(recordingHovered ? 0.82 : 1)))
            .scaleEffect(recordingHovered ? 1.05 : 1)
    }
}

// MARK: - Waveform

struct WaveformView: View {
    let level: Float
    let isActive: Bool

    private let barCount = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<barCount, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(VocaTheme.accent)
                    .frame(width: 3, height: barHeight(for: i))
                    .animation(reduceMotion ? nil : .linear(duration: 0.06), value: level)
            }
        }
    }

    private func barHeight(for index: Int) -> CGFloat {
        guard isActive else { return 4 }
        let center = Float(barCount / 2)
        let distance = abs(Float(index) - center) / center
        let wave = (1.0 - distance * 0.5) * level
        return CGFloat(max(4, min(18, wave * 18)))
    }
}
