import SwiftUI
import AVFoundation
import CoreGraphics
import ApplicationServices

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
        .frame(width: 480, height: 560)
        .task { refresh() }
        .onReceive(
            NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)
        ) { _ in
            refresh()
        }
    }

    // MARK: - Header

    private var headerSection: some View {
        VStack(spacing: VocaTheme.space2) {
            VocaLogo(size: 64)
                .padding(.top, 44)

            Text("Добро пожаловать в Voca")
                .font(.system(size: 22, weight: .bold))
                .foregroundStyle(VocaTheme.textPrimary)

            Text("Выдайте разрешения для полноценной работы")
                .font(.system(size: 13))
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
                description: "Запись голоса для распознавания речи",
                status: mic,
                onTap: requestMicrophone
            )
            PermissionCard(
                icon: "accessibility",
                iconColor: .blue,
                title: "Универсальный доступ",
                description: "Вставка текста (⌘V) в активное приложение",
                status: ax,
                deepLink: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"
            )
            PermissionCard(
                icon: "keyboard.fill",
                iconColor: .purple,
                title: "Мониторинг ввода",
                description: "Глобальный хоткей push-to-talk для записи",
                status: im,
                deepLink: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent"
            )
        }
        .padding(.horizontal, 24)
    }

    // MARK: - Continue

    private var continueButton: some View {
        Button {
            onboardingCompleted = true
            NotificationCenter.default.post(name: .vocaOnboardingCompleted, object: nil)
        } label: {
            Text("Продолжить")
                .font(.system(size: 14, weight: .semibold))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 11)
                .background(
                    LinearGradient(
                        colors: [VocaTheme.accent, VocaTheme.accentWarm],
                        startPoint: .leading,
                        endPoint: .trailing
                    )
                )
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusMD))
        }
        .buttonStyle(.plain)
        .padding(.horizontal, 24)
        .padding(.bottom, 28)
    }

    // MARK: - Permissions

    private func refresh() {
        mic = micStatus()
        ax = axStatus()
        im = inputMonitoringStatus()
    }

    private func requestMicrophone() {
        AVCaptureDevice.requestAccess(for: .audio) { _ in
            Task { @MainActor in self.mic = micStatus() }
        }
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

    @State private var buttonHovered = false

    var body: some View {
        HStack(spacing: VocaTheme.space4) {
            Image(systemName: icon)
                .font(.system(size: 18))
                .foregroundStyle(iconColor)
                .frame(width: 42, height: 42)
                .background(iconColor.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusSM))

            VStack(alignment: .leading, spacing: VocaTheme.space1) {
                Text(title)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(VocaTheme.textPrimary)
                Text(description)
                    .font(.system(size: 11))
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
        .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusLG))
        .animation(.easeOut(duration: 0.2), value: status)
    }

    private var actionButton: some View {
        Button {
            if let onTap {
                onTap()
            } else if let link = deepLink, let url = URL(string: link) {
                NSWorkspace.shared.open(url)
            }
        } label: {
            Text("Разрешить")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(VocaTheme.textPrimary)
                .padding(.horizontal, VocaTheme.space2)
                .padding(.vertical, VocaTheme.space1)
                .background(buttonHovered ? VocaTheme.textMuted.opacity(0.2) : VocaTheme.surfaceElevated)
                .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusSM))
                .animation(.easeOut(duration: 0.15), value: buttonHovered)
        }
        .buttonStyle(.plain)
        .onHover { buttonHovered = $0 }
    }
}
