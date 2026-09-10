import AppKit

/// Captures the frontmost application before recording starts.
enum ActiveApp {
    struct Info {
        let bundleIdentifier: String?
        let localizedName: String?
        let runningApp: NSRunningApplication?   // held for activation at paste time

        var displayName: String {
            localizedName ?? bundleIdentifier ?? "Unknown"
        }
    }

    static func capture() -> Info {
        let app = NSWorkspace.shared.frontmostApplication
        return Info(
            bundleIdentifier: app?.bundleIdentifier,
            localizedName: app?.localizedName,
            runningApp: app
        )
    }

    /// Следит за сменой активного приложения и заранее просит его включить
    /// дерево доступности. Без этого приложения на Chromium отдают
    /// сфокусированное поле только со второй диктовки.
    @MainActor
    static func watchForAccessibilityPreparation() {
        let center = NSWorkspace.shared.notificationCenter
        center.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { notification in
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                FocusedTextTarget.prepareAccessibility(for: app)
            }
        }
        FocusedTextTarget.prepareAccessibility(for: NSWorkspace.shared.frontmostApplication)
    }
}
