import AVFoundation
import ApplicationServices
import CoreGraphics
import SwiftUI

// MARK: - Permission status helpers

private enum PermissionStatus {
    case granted, denied, undetermined

    var isGranted: Bool { self == .granted }
}

private func micStatus() -> PermissionStatus {
    switch AVCaptureDevice.authorizationStatus(for: .audio) {
    case .authorized: return .granted
    case .denied, .restricted: return .denied
    default: return .undetermined
    }
}

private func axStatus() -> PermissionStatus {
    AXIsProcessTrusted() ? .granted : .denied
}

private func inputMonitoringStatus() -> PermissionStatus {
    CGPreflightListenEventAccess() ? .granted : .denied
}

// MARK: - View

@MainActor
struct OnboardingView: View {
    @AppStorage("recording_hotkey") private var recordingHotkey = Preferences.defaultRecordingHotkey
    @AppStorage("onboarding_completed") private var onboardingCompleted = false

    @State private var mic: PermissionStatus = micStatus()
    @State private var ax: PermissionStatus = axStatus()
    @State private var im: PermissionStatus = inputMonitoringStatus()

    var body: some View {
        ZStack {
            VocaTheme.background.ignoresSafeArea()

            VStack(spacing: 0) {
                headerSection

                permissionsSection

                Spacer()

                continueButton
            }
        }
        .frame(width: 520, height: 590)
        .task { refresh() }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            refresh()
        }
    }

    // MARK: - Header

    private let heroLogoSize: CGFloat = 68

    private var headerSection: some View {
        VStack(spacing: VocaTheme.space2) {
            VocaLogo(size: heroLogoSize)
                .padding(.top, 44)

            Text("Добро пожаловать в Voca")
                .font(VocaTheme.fontDisplay)
                .foregroundStyle(VocaTheme.textPrimary)

            Text("Выдайте разрешения для полноценной работы")
                .font(VocaTheme.fontBody)
                .foregroundStyle(VocaTheme.textSecondary)
        }
        .padding(.bottom, 28)
    }

    // MARK: - Permission cards

    private var permissionsSection: some View {
        VStack(spacing: VocaTheme.space2) {
            PermissionCard(
                icon: "mic.fill",
                iconColor: VocaTheme.accent,
                title: "Микрофон",
                description: "Запись голоса для распознавания. Без него диктовка не запустится",
                status: mic,
                onTap: requestMicrophone
            )
            PermissionCard(
                icon: "accessibility",
                iconColor: VocaTheme.accentWarm,
                title: "Универсальный доступ",
                description: "Вставка текста в активное окно. Без него текст останется только в истории",
                status: ax,
                deepLink: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility",
                onTap: requestAccessibility
            )
            PermissionCard(
                icon: "keyboard.fill",
                iconColor: VocaTheme.accent,
                title: "Мониторинг ввода",
                description: "Горячая клавиша поверх других приложений. Без него запись включается только из меню",
                status: im,
                deepLink: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent",
                onTap: requestInputMonitoring
            )

            Text(
                "После выдачи разрешений клавиша \(GlobalHotkey.HotkeyConfig.label(forJSON: recordingHotkey)) заработает сама, перезапуск не нужен"
            )
            .font(VocaTheme.fontCaption)
            .foregroundStyle(VocaTheme.textMuted)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.top, VocaTheme.space2)

            Text("Разрешения: \(grantedCount) из 3")
                .font(VocaTheme.fontCaptionMedium)
                .foregroundStyle(grantedCount == 3 ? VocaTheme.success : VocaTheme.textSecondary)
        }
        .padding(.horizontal, VocaTheme.space6)
    }

    // MARK: - Continue

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var continueButton: some View {
        VStack(spacing: VocaTheme.space3) {
            if grantedCount == 3 {
                hotkeyReadyHint
                    .transition(reduceMotion ? .opacity : .opacity.combined(with: .scale(scale: 0.95)))
            }

            Button {
                onboardingCompleted = true
                NotificationCenter.default.post(name: .vocaOnboardingCompleted, object: nil)
            } label: {
                Text("Продолжить")
                    .font(VocaTheme.fontBodyMedium)
                    .frame(maxWidth: .infinity, minHeight: 34)
            }
            .buttonStyle(.borderedProminent)
            .tint(VocaTheme.accent)
            .controlSize(.large)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionStandard), value: grantedCount == 3)
        .padding(.horizontal, VocaTheme.space6)
        .padding(.bottom, 28)
    }

    /// Shown once all three permissions are granted — makes the push-to-talk
    /// combo impossible to miss, right before the user leaves onboarding.
    private var hotkeyReadyHint: some View {
        HStack(spacing: VocaTheme.space2) {
            Image(systemName: "checkmark.circle.fill")
                .foregroundStyle(VocaTheme.success)
            Text("Готово! Удерживайте")
                .foregroundStyle(VocaTheme.textPrimary)
            Text(GlobalHotkey.HotkeyConfig.label(forJSON: recordingHotkey))
                .font(VocaTheme.fontCaptionMedium)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(VocaTheme.accent.opacity(0.15), in: RoundedRectangle(cornerRadius: 5))
                .foregroundStyle(VocaTheme.accent)
            Text("для диктовки")
                .foregroundStyle(VocaTheme.textPrimary)
        }
        .font(VocaTheme.fontCaptionMedium)
        .padding(.vertical, VocaTheme.space2)
        .frame(maxWidth: .infinity)
        .background(VocaTheme.success.opacity(0.08), in: RoundedRectangle(cornerRadius: VocaTheme.radiusMD))
    }

    // MARK: - Permissions

    private func refresh() {
        mic = micStatus()
        ax = axStatus()
        im = inputMonitoringStatus()
    }

    private var grantedCount: Int {
        [mic, ax, im].filter(\.isGranted).count
    }

    private func requestMicrophone() {
        AVCaptureDevice.requestAccess(for: .audio) { _ in
            Task { @MainActor in self.mic = micStatus() }
        }
    }

    /// Системный запрос вносит Voca в список настроек. Без него панель
    /// открывается пустой: приложения, которое ни разу не просило доступ,
    /// в списке нет, и включать человеку нечего.
    private func requestAccessibility() {
        // Ключ берётся строкой: kAXTrustedCheckOptionPrompt объявлен
        // изменяемой глобальной переменной, и строгая конкурентность Swift 6
        // обращаться к ней не даёт.
        let options = ["AXTrustedCheckOptionPrompt": true]
        _ = AXIsProcessTrustedWithOptions(options as CFDictionary)
    }

    private func requestInputMonitoring() {
        GlobalHotkey.shared.requestInputMonitoring()
    }
}

// MARK: - Permission card

private struct PermissionCard: View {
    let icon: String
    let iconColor: Color
    let title: String
    let description: String
    let status: PermissionStatus

    var deepLink: String? = nil
    var onTap: (() -> Void)? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: VocaTheme.space4) {
            Image(systemName: icon)
                .font(.system(size: 20))
                .foregroundStyle(iconColor)
                .frame(width: 42, height: 42)
                .background(iconColor.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusSM))

            VStack(alignment: .leading, spacing: VocaTheme.space1) {
                Text(title)
                    .font(VocaTheme.fontBodyMedium)
                    .foregroundStyle(VocaTheme.textPrimary)
                Text(description)
                    .font(VocaTheme.fontCaption)
                    .foregroundStyle(VocaTheme.textSecondary)
                    .lineLimit(2)
            }

            Spacer()

            if status.isGranted {
                Image(systemName: "checkmark.circle.fill")
                    .font(.system(size: 20))
                    .foregroundStyle(VocaTheme.success)
                    .transition(.scale.combined(with: .opacity))
            } else {
                actionButton
            }
        }
        .padding(VocaTheme.space4)
        .background(VocaTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusLG, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: VocaTheme.radiusLG, style: .continuous)
                .stroke(VocaTheme.border, lineWidth: 1)
        }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionStandard), value: status)
    }

    private var actionButton: some View {
        Button {
            // Сначала системный запрос: он вносит приложение в список
            // настроек. Затем открывается сама панель, чтобы человек не искал
            // её руками. Раньше одно исключало другое, и панель открывалась
            // без Voca в списке.
            onTap?()
            if let link = deepLink, let url = URL(string: link) {
                NSWorkspace.shared.open(url)
            }
        } label: {
            Text("Разрешить")
                .font(VocaTheme.fontCaptionMedium)
        }
        .buttonStyle(.bordered)
        .controlSize(.small)
    }
}
