import SwiftUI
import AppKit

// MARK: - Panel sizes per state

private enum FlowBarSize {
    // Fixed width — pill never resizes when state changes, only content crossfades
    static let pill = NSSize(width: 168, height: 36)
    static let idle = pill
    static let recording = pill
    static let transcribing = pill
}

// MARK: - NSPanel

/// Floating pill panel — always visible on top of all windows and Spaces.
/// Wispr Flow style: compact in idle, expands during recording/transcribing.
/// NSVisualEffectView (.hudWindow, behindWindow) gives true frosted-glass blur.
@MainActor
final class FlowBarPanel: NSPanel, NSWindowDelegate {
    static let shared = FlowBarPanel()

    private var hostingView: NSHostingView<FlowBarView>?
    private var effectView: NSVisualEffectView?
    private var isResizing = false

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
            rootView: FlowBarView(dictation: dictation, panel: self)
        )
        hosting.wantsLayer = true
        hosting.layer?.backgroundColor = .clear
        hosting.autoresizingMask = [.width, .height]

        blur.addSubview(hosting)
        contentView = blur
        effectView = blur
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

    // MARK: - Resize (center-X anchored, animated)

    func resize(to size: NSSize) {
        let centerX = frame.midX
        let y = frame.minY
        let newFrame = NSRect(
            x: centerX - size.width / 2,
            y: y,
            width: size.width,
            height: size.height
        )
        isResizing = true
        NSAnimationContext.runAnimationGroup({ ctx in
            ctx.duration = 0.2
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            self.setFrame(newFrame, display: true, animate: true)
        }, completionHandler: {
            DispatchQueue.main.async { self.isResizing = false }
        })
    }

    // MARK: - NSWindowDelegate — save position on user drag

    func windowDidMove(_ notification: Notification) {
        guard !isResizing else { return }
        savePosition()
    }

    // MARK: - Position persistence (stores center-X so resize doesn't drift)

    private func restorePosition() {
        let stored = Preferences.shared.recordingOverlayPosition
        if let data = stored.data(using: .utf8),
           let pos = try? JSONDecoder().decode(OverlayPosition.self, from: data),
           let cx = pos.centerX, let y = pos.y {
            setFrameOrigin(NSPoint(x: cx - frame.width / 2, y: y))
        } else {
            placeAtBottomCenter()
        }
    }

    private func placeAtBottomCenter() {
        guard let screen = NSScreen.main else { return }
        let work = screen.visibleFrame
        setFrameOrigin(NSPoint(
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
    let dictation: DictationModel
    let panel: FlowBarPanel

    var body: some View {
        pillContent
            .padding(.horizontal, 14)
            .frame(maxWidth: .infinity, minHeight: 36, maxHeight: 36)
            .onChange(of: dictation.state) { _, newState in
                switch newState {
                case .idle, .done, .error:
                    panel.resize(to: FlowBarSize.idle)
                case .recording:
                    panel.resize(to: FlowBarSize.recording)
                case .transcribing:
                    panel.resize(to: FlowBarSize.transcribing)
                }
            }
    }

    @ViewBuilder
    private var pillContent: some View {
        switch dictation.state {
        case .idle, .done, .error:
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

    // MARK: - Idle — tap logo/text to record, gear opens settings

    @State private var idleHovered = false
    @State private var gearHovered = false

    private var idleView: some View {
        HStack(spacing: 0) {
            Button {
                Task { await dictation.startRecording() }
            } label: {
                HStack(spacing: VocaTheme.space1 + 3) {
                    VocaLogo(size: 20)
                    Text("Voca")
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(.white.opacity(idleHovered ? 1.0 : 0.85))
                }
            }
            .buttonStyle(.plain)
            .onHover { idleHovered = $0 }
            .animation(.easeOut(duration: 0.15), value: idleHovered)
            .help("Нажми для записи")

            Spacer()

            Button {
                NSApp.sendAction(Selector(("showSettingsWindow:")), to: nil, from: nil)
                NSApp.activate()
            } label: {
                Image(systemName: "gearshape")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.white.opacity(gearHovered ? 0.9 : 0.55))
                    .animation(.easeOut(duration: 0.15), value: gearHovered)
            }
            .buttonStyle(.plain)
            .onHover { gearHovered = $0 }
            .help("Настройки")
        }
    }

    // MARK: - Recording — waveform + timer + stop

    private var recordingView: some View {
        HStack(spacing: 6) {
            Image(systemName: "mic.fill")
                .font(.system(size: 11))
                .foregroundStyle(VocaTheme.accent)
                .symbolEffect(.pulse, isActive: true)

            WaveformView(level: dictation.rmsLevel, isActive: true)
                .frame(width: 32, height: 16)

            Text(dictation.timerDisplay)
                .font(.system(size: 12, weight: .medium, design: .monospaced))
                .foregroundStyle(.white)
                .frame(width: 32, alignment: .leading)

            stopButton
        }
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
                .foregroundStyle(.white)
        }
    }

    // MARK: - Stop button

    private var stopButton: some View {
        Button {
            Task { await dictation.stopRecording() }
        } label: {
            Image(systemName: "stop.fill")
                .font(.system(size: 9, weight: .bold))
                .foregroundStyle(.white)
                .frame(width: 22, height: 22)
                .background(Circle().fill(Color.red))
        }
        .buttonStyle(.plain)
        .help("Остановить запись")
    }
}

// MARK: - Waveform

struct WaveformView: View {
    let level: Float
    let isActive: Bool

    private let barCount = 5

    var body: some View {
        HStack(spacing: 2) {
            ForEach(0..<barCount, id: \.self) { i in
                RoundedRectangle(cornerRadius: 2)
                    .fill(VocaTheme.accent)
                    .frame(width: 3, height: barHeight(for: i))
                    .animation(
                        .easeInOut(duration: 0.15).delay(Double(i) * 0.02),
                        value: level
                    )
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
