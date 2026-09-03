import SwiftUI
import SwiftData
import AppKit

@main
struct VocaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage("theme") private var theme: AppTheme = .auto
    @ObservedObject private var l10n = LocalizationManager.shared

    private let dictation = DictationModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(dictation)
                .vocaColorScheme(theme)
                .vocaLocale(l10n.language)
        } label: {
            MenuBarIcon(dictation: dictation)
        }
        .menuBarExtraStyle(.window)

        Window("Voca", id: "main") {
            MainWindow()
                .environment(dictation)
                .modelContainer(AppContainer.shared)
                .vocaColorScheme(theme)
                .vocaLocale(l10n.language)
        }
        .windowToolbarStyle(.unifiedCompact)
        .defaultSize(width: 900, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        // Standard Preferences window — opened via ⚙ in flow bar or ⌘, shortcut
        Settings {
            SettingsView()
                .frame(width: 680, height: 620)
                .tint(VocaTheme.accent)
                .vocaColorScheme(theme)
                .vocaLocale(l10n.language)
        }
    }
}

/// Menu bar label: template SF Symbol (the gradient VocaLogo view renders
/// blank in the menu bar). Turns into a red badge while recording.
private struct MenuBarIcon: View {
    let dictation: DictationModel

    // The menu bar label is the only always-mounted SwiftUI view in a menu
    // bar app — so the "open main window" hook lives here, where the
    // openWindow action is available.
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Image(systemName: dictation.isRecording ? "ear.badge.waveform" : "ear")
            .symbolRenderingMode(.monochrome)
            .foregroundStyle(.primary)
            .symbolEffect(.variableColor.iterative, options: .repeating, isActive: dictation.isRecording)
            .accessibilityLabel("Voca")
            .onReceive(NotificationCenter.default.publisher(for: .vocaOpenMainWindow)) { _ in
                openWindow(id: "main")
                NSApp.activate()
            }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var onboardingWindow: NSWindow?
    private var onboardingObserver: NSObjectProtocol?
    private var toggleHistoryObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(Preferences.shared.showAppInTaskbar ? .regular : .accessory)

        // До того, как окно истории покажет записи: просроченного человек
        // видеть не должен.
        HistoryMaintenance.applyRetentionDefaultOnFirstRun(Preferences.shared)
        HistoryMaintenance.purgeExpiredEntries(retention: Preferences.shared.historyRetention)

        if Preferences.shared.usesLocalModel {
            Task { @MainActor in
                await LocalParakeetTranscriber.shared.prepare()
                // Warm the streaming model too, otherwise the first hotkey
                // press pays for loading it (~600 MB) and appears to hang.
                if Preferences.shared.liveStreaming {
                    await StreamingTranscriber.shared.prepare()
                }
            }
        }

        if !UserDefaults.standard.bool(forKey: "onboarding_completed") {
            showOnboarding()
        }

        // Handled here rather than in a SwiftUI view: the delegate is always
        // alive, and window state is read from AppKit instead of a flag that
        // a missed onDisappear can leave stale.
        toggleHistoryObserver = NotificationCenter.default.addObserver(
            forName: .vocaToggleHistory,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { Self.toggleHistoryWindow() }
        }
    }

    /// Bring the history window up, focus it if it is already open behind
    /// something, and close it when it is the window you are looking at.
    private static func toggleHistoryWindow() {
        let main = NSApp.windows.first {
            ($0.identifier?.rawValue.hasPrefix("main") ?? false) || $0.title == "Voca"
        }
        let showHistory = {
            NotificationCenter.default.post(
                name: .vocaOpenMainWindow, object: nil, userInfo: ["screen": "history"]
            )
        }

        guard let main, main.isVisible else {
            showHistory()
            NSApp.activate()
            return
        }
        if NSApp.isActive, main.isKeyWindow {
            main.close()
        } else {
            showHistory()
            NSApp.activate()
            main.makeKeyAndOrderFront(nil)
        }
    }

    private func showOnboarding() {
        // AppKit-hosted window — doesn't see Scene `.environment`, so the
        // language is fixed at creation time (see LocalizationManager doc).
        let language = Preferences.shared.language
        let theme = Preferences.shared.theme
        let hosting = NSHostingController(
            rootView: OnboardingView()
                .vocaLocale(language)
                .vocaColorScheme(theme)
        )
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = String(localized: "Добро пожаловать в Voca", locale: Locale(identifier: language.rawValue))
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 520, height: 590))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        onboardingWindow = window

        onboardingObserver = NotificationCenter.default.addObserver(
            forName: .vocaOnboardingCompleted,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onboardingWindow?.close()
                self?.onboardingWindow = nil
                if let obs = self?.onboardingObserver {
                    NotificationCenter.default.removeObserver(obs)
                    self?.onboardingObserver = nil
                }
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "voca" {
            if url.host == "open-main" {
                let screen = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                    .queryItems?.first(where: { $0.name == "screen" })?.value
                NotificationCenter.default.post(
                    name: .vocaOpenMainWindow,
                    object: nil,
                    userInfo: screen.map { ["screen": $0] }
                )
            } else {
                NotificationCenter.default.post(
                    name: .vocaAuthCallback,
                    object: nil,
                    userInfo: ["url": url]
                )
            }
        }
    }

    // `open -a Voca` on a running instance (menu bar app, no Dock icon) —
    // show the main window instead of doing nothing
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NotificationCenter.default.post(name: .vocaOpenMainWindow, object: nil)
        return false
    }
}

extension Notification.Name {
    static let vocaAuthCallback = Notification.Name("VocaAuthCallback")
    static let vocaOnboardingCompleted = Notification.Name("VocaOnboardingCompleted")
    static let vocaOpenMainWindow = Notification.Name("VocaOpenMainWindow")
    static let vocaToggleHistory = Notification.Name("VocaToggleHistory")
}
