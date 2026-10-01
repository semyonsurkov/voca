import SwiftUI
import AppKit

struct MenuBarView: View {
    @Environment(DictationModel.self) private var dictation
    @Environment(\.openWindow) private var openWindow
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var recordHovered = false
    @State private var openWindowHovered = false
    @State private var quitHovered = false
    // Читается здесь, а не через Preferences.shared: @AppStorage внутри класса
    // не публикует изменения, и панель могла бы утверждать «данные не покидают
    // этот Mac» уже после переключения на облачного провайдера.
    @AppStorage("offline_mode") private var offlineMode = false

    var body: some View {
        VStack(spacing: 0) {
            headerSection
            Divider()
            dictationSection
            Divider()
            modeSection
            Divider()
            if let issue = dictation.hotkeyPermissionIssue {
                permissionWarning(issue)
                Divider()
            }
            if !dictation.lastTranscript.isEmpty {
                lastTranscriptSection
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .move(edge: .top)))
                Divider()
            }
            quickLinksSection
            Divider()
            quitButton
        }
        .frame(width: 280)
        .background(VocaTheme.surface)
        .tint(VocaTheme.accent)
    }

    // MARK: - Sections

    private var headerSection: some View {
        HStack {
            VocaLogo(size: 24)
            VStack(alignment: .leading, spacing: 1) {
                Text("Voca").font(.headline)
                Text(dictation.isRecording ? "Идёт запись" : "Голосовой ввод")
                    .font(.caption2)
                    .foregroundStyle(dictation.isRecording ? VocaTheme.accent : .secondary)
            }
            Spacer()
            Button {
                openWindow(id: "main")
                NSApp.activateShowingWindow()
            } label: {
                Image(systemName: "arrow.up.right.square")
                    .foregroundStyle(openWindowHovered ? VocaTheme.textPrimary : .secondary)
                    .frame(width: 26, height: 26)
                    .background(.quaternary.opacity(openWindowHovered ? 1 : 0), in: RoundedRectangle(cornerRadius: VocaTheme.radiusSM))
            }
            .buttonStyle(.plain)
            .onHover { openWindowHovered = $0 }
            .help("Открыть главное окно")
            .accessibilityLabel("Открыть главное окно Voca")
        }
        .padding(.horizontal, VocaTheme.space3)
        .padding(.vertical, VocaTheme.space3)
    }

    private var dictationSection: some View {
        Button {
            Task {
                if dictation.isRecording {
                    await dictation.stopRecording()
                } else {
                    await dictation.startRecording()
                }
            }
        } label: {
            HStack(spacing: VocaTheme.space3) {
                // Monochrome like the rest of the menu — red only while recording
                ZStack {
                    Circle()
                        .fill(dictation.isRecording ? AnyShapeStyle(VocaTheme.recording) : AnyShapeStyle(.quaternary))
                    if dictation.isTranscribing {
                        ProgressView().controlSize(.small)
                    } else {
                        Image(systemName: dictation.isRecording ? "stop.fill" : "mic.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(dictation.isRecording ? VocaTheme.textOnAccent : VocaTheme.textPrimary)
                    }
                }
                .frame(width: 32, height: 32)

                VStack(alignment: .leading, spacing: 2) {
                    Text(dictation.isRecording ? "Остановить запись" : dictationButtonLabel)
                        .font(VocaTheme.fontBodyMedium)
                    Text(dictation.isRecording ? dictation.timerDisplay : "Удерживайте ⌃⌥")
                        .font(VocaTheme.fontCaption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: "chevron.right")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.tertiary)
            }
            .frame(maxWidth: .infinity)
        }
        .buttonStyle(CompactRecordButtonStyle(
            isRecording: dictation.isRecording,
            isHovered: recordHovered
        ))
        .disabled(dictation.isTranscribing)
        .onHover { recordHovered = $0 }
        .padding(VocaTheme.space3)
    }

    /// Режим распознавания виден без захода в настройки: человек должен
    /// понимать, покидает ли его речь этот компьютер, до того как заговорит.
    private var modeSection: some View {
        HStack(spacing: VocaTheme.space2) {
            Image(systemName: usesLocalModel ? "lock.laptopcomputer" : "cloud")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(usesLocalModel ? VocaTheme.success : VocaTheme.textMuted)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(usesLocalModel ? "Локальное распознавание" : "Облачное распознавание")
                    .font(VocaTheme.fontCaption)
                Text(usesLocalModel
                     ? "Аудио и текст не покидают этот Mac"
                     : "Аудио отправляется внешнему провайдеру")
                    .font(VocaTheme.fontCaption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, VocaTheme.space3)
        .padding(.vertical, VocaTheme.space2)
        .accessibilityElement(children: .combine)
    }

    private var usesLocalModel: Bool {
        #if OFFLINE_ONLY
        true
        #else
        offlineMode
        #endif
    }

    /// Молчащая горячая клавиша выглядит как поломка приложения, поэтому
    /// причина называется прямо, со ссылкой на нужный раздел настроек.
    private func permissionWarning(_ issue: DictationModel.HotkeyPermissionIssue) -> some View {
        HStack(spacing: VocaTheme.space2) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(VocaTheme.warning)
                .frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(issue.message)
                    .font(VocaTheme.fontCaption)
                    .fixedSize(horizontal: false, vertical: true)
                if let url = issue.settingsURL {
                    Button("Открыть системные настройки") { NSWorkspace.shared.open(url) }
                        .buttonStyle(.link)
                        .font(VocaTheme.fontCaption)
                }
            }
            Spacer()
        }
        .padding(.horizontal, VocaTheme.space3)
        .padding(.vertical, VocaTheme.space2)
    }

    private var lastTranscriptSection: some View {
        VStack(alignment: .leading, spacing: VocaTheme.space1) {
            Text("Последняя запись")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(dictation.lastTranscript)
                .font(VocaTheme.fontBody)
                .lineLimit(3)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, alignment: .leading)

            if let app = dictation.capturedApp {
                Text("→ \(app.displayName)")
                    .font(.caption)
                    .foregroundStyle(VocaTheme.textMuted)
            }
        }
        .padding(VocaTheme.space3)
    }

    private var quickLinksSection: some View {
        VStack(spacing: 0) {
            MenuBarLink(title: "История", systemImage: "clock", action: .main)
            MenuBarLink(title: "Настройки", systemImage: "gearshape", action: .settings)
        }
        .padding(VocaTheme.space2)
    }

    private var quitButton: some View {
        Button("Выйти из Voca") {
            NSApp.terminate(nil)
        }
        .buttonStyle(.plain)
        .foregroundStyle(quitHovered ? VocaTheme.textPrimary : .secondary)
        .font(.caption)
        .frame(maxWidth: .infinity)
        .contentShape(Rectangle())
        .padding(.vertical, VocaTheme.space2)
        .onHover { quitHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: quitHovered)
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
    @State private var hovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button {
            switch action {
            case .main:
                openWindow(id: "main")
                NSApp.activateShowingWindow()
            case .settings:
                openWindow(id: "main")
                NSApp.activateShowingWindow()
                openSettings()
            }
        } label: {
            HStack {
                Image(systemName: systemImage)
                    .frame(width: 16)
                    .foregroundStyle(hovered ? VocaTheme.textPrimary : VocaTheme.textSecondary)
                Text(title)
                Spacer()
            }
            .padding(.horizontal, VocaTheme.space3)
            .padding(.vertical, VocaTheme.space1 + 2)
            .contentShape(Rectangle())
            .background(
                RoundedRectangle(cornerRadius: VocaTheme.radiusSM)
                    .fill(hovered ? VocaTheme.surfaceElevated : .clear)
                    .padding(.horizontal, VocaTheme.space1)
            )
        }
        .buttonStyle(.plain)
        .foregroundStyle(VocaTheme.textPrimary)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: hovered)
    }
}

// MARK: - Record button

private struct CompactRecordButtonStyle: ButtonStyle {
    let isRecording: Bool
    let isHovered: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(VocaTheme.space3)
            .background(
                RoundedRectangle(cornerRadius: VocaTheme.radiusLG, style: .continuous)
                    .fill(isHovered ? VocaTheme.surfaceElevated : VocaTheme.background)
            )
            .overlay {
                RoundedRectangle(cornerRadius: VocaTheme.radiusLG, style: .continuous)
                    .stroke(isRecording ? VocaTheme.recording.opacity(0.45) : VocaTheme.border, lineWidth: 1)
            }
            .foregroundStyle(VocaTheme.textPrimary)
            .scaleEffect(configuration.isPressed ? 0.98 : 1.0)
            .opacity(isEnabled ? 1 : 0.48)
            .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: configuration.isPressed || isHovered)
    }
}
