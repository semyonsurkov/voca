import SwiftUI

struct MenuBarView: View {
    @Environment(DictationModel.self) private var dictation
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            Divider()
            dictationSection
            Divider()
            if !dictation.lastTranscript.isEmpty {
                lastTranscriptSection
                Divider()
            }
            quickLinksSection
            Divider()
            quitButton
        }
        .frame(width: 280)
        .background(VocaTheme.surface)
    }

    // MARK: - Sections

    private var headerSection: some View {
        HStack {
            Image(systemName: dictation.isRecording ? "mic.fill" : "mic")
                .foregroundStyle(dictation.isRecording ? VocaTheme.accent : .secondary)
                .symbolEffect(.pulse, isActive: dictation.isRecording)
            Text("Voca")
                .font(.headline)
            Spacer()
            Button {
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            } label: {
                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, VocaTheme.space4)
        .padding(.vertical, 12)
    }

    private var dictationSection: some View {
        VStack(spacing: VocaTheme.space2) {
            // Big record button
            Button {
                Task {
                    if dictation.isRecording {
                        await dictation.stopRecording()
                    } else {
                        await dictation.startRecording()
                    }
                }
            } label: {
                HStack {
                    if dictation.isBusy {
                        ProgressView()
                            .scaleEffect(0.7)
                            .frame(width: 16, height: 16)
                    } else {
                        Image(systemName: dictation.isRecording ? "stop.fill" : "mic.circle.fill")
                            .font(.system(size: 16))
                    }
                    Text(dictation.isRecording ? "Остановить \(dictation.timerDisplay)" : dictationButtonLabel)
                        .font(.system(size: 14, weight: .medium))
                }
                .frame(maxWidth: .infinity)
            }
            .buttonStyle(PrimaryButtonStyle(isRecording: dictation.isRecording))
            .disabled(dictation.isTranscribing)

            // Status / hotkey hint
            Text(dictation.isRecording ? "" : "Удерживай ⌃⌥ для записи")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(height: 16)
        }
        .padding(VocaTheme.space4)
    }

    private var lastTranscriptSection: some View {
        VStack(alignment: .leading, spacing: VocaTheme.space1) {
            Text("Последняя запись")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(dictation.lastTranscript)
                .font(.system(size: 13))
                .lineLimit(3)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let app = dictation.capturedApp {
                Text("→ \(app.displayName)")
                    .font(.caption)
                    .foregroundStyle(VocaTheme.textMuted)
            }
        }
        .padding(.horizontal, VocaTheme.space4)
        .padding(.vertical, VocaTheme.space2)
    }

    private var quickLinksSection: some View {
        VStack(spacing: 2) {
            MenuBarLink(title: "История", systemImage: "clock", action: .main)
            MenuBarLink(title: "Настройки", systemImage: "gearshape", action: .settings)
        }
        .padding(.vertical, 4)
    }

    private var quitButton: some View {
        Button("Выйти из Voca") {
            NSApp.terminate(nil)
        }
        .buttonStyle(.plain)
        .foregroundStyle(.secondary)
        .font(.caption)
        .padding(.vertical, 8)
    }

    // MARK: - Helpers

    private var dictationButtonLabel: String {
        switch dictation.state {
        case .transcribing: return "Распознаю…"
        case .done: return "Готово ✓"
        case .error: return "Ошибка"
        default: return "Начать диктовку"
        }
    }
}

// MARK: - MenuBarLink

struct MenuBarLink: View {
    enum LinkAction { case main, settings }

    var title: String
    var systemImage: String
    var action: LinkAction

    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Button {
            switch action {
            case .main:
                openWindow(id: "main")
                NSApp.activate(ignoringOtherApps: true)
            case .settings:
                openSettings()
            }
        } label: {
            HStack {
                Image(systemName: systemImage)
                    .frame(width: 16)
                    .foregroundStyle(.secondary)
                Text(title)
                Spacer()
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: - PrimaryButtonStyle

struct PrimaryButtonStyle: ButtonStyle {
    var isRecording: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.horizontal, VocaTheme.space4)
            .padding(.vertical, 10)
            .background(
                (isRecording ? Color.red : VocaTheme.accent)
                    .opacity(configuration.isPressed ? 0.8 : 1.0)
            )
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusMD))
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .animation(.easeOut(duration: 0.15), value: configuration.isPressed)
    }
}
