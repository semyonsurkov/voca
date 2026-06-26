import SwiftUI
import SwiftData
import AppKit

@main
struct VocaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate

    private let dictation = DictationModel()

    var body: some Scene {
        MenuBarExtra {
            MenuBarView()
                .environment(dictation)
        } label: {
            VocaLogo(size: 16)
        }
        .menuBarExtraStyle(.window)

        Window("Voca", id: "main") {
            MainWindow()
                .environment(dictation)
                .modelContainer(for: TranscriptEntry.self)
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 900, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        // Standard Preferences window — opened via ⚙ in flow bar or ⌘, shortcut
        Settings {
            SettingsView()
                .frame(width: 520)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var onboardingWindow: NSWindow?
    private var onboardingObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)

        if !UserDefaults.standard.bool(forKey: "onboarding_completed") {
            showOnboarding()
        }
    }

    private func showOnboarding() {
        let hosting = NSHostingController(rootView: OnboardingView())
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = "Добро пожаловать в Voca"
        window.titlebarAppearsTransparent = true
        window.backgroundColor = NSColor(VocaTheme.background)
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 480, height: 560))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activate()
        onboardingWindow = window

        onboardingObserver = NotificationCenter.default.addObserver(
            forName: .vocaOnboardingCompleted,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.onboardingWindow?.close()
            self?.onboardingWindow = nil
            if let obs = self?.onboardingObserver {
                NotificationCenter.default.removeObserver(obs)
                self?.onboardingObserver = nil
            }
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "voca" {
            NotificationCenter.default.post(
                name: .vocaAuthCallback,
                object: nil,
                userInfo: ["url": url]
            )
        }
    }
}

extension Notification.Name {
    static let vocaAuthCallback = Notification.Name("VocaAuthCallback")
    static let vocaOnboardingCompleted = Notification.Name("VocaOnboardingCompleted")
}
