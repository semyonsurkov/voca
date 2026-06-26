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

    /// Captures the frontmost non-Voca app (for when Voca's popover has focus).
    static func captureExcludingSelf() -> Info? {
        let selfBundle = Bundle.main.bundleIdentifier
        let app = NSWorkspace.shared.runningApplications.first {
            $0.isActive == false &&
            $0.activationPolicy == .regular &&
            $0.bundleIdentifier != selfBundle
        }
        // Prefer the actually frontmost if it's not us
        let front = NSWorkspace.shared.frontmostApplication
        if front?.bundleIdentifier != selfBundle, let front {
            return Info(bundleIdentifier: front.bundleIdentifier,
                        localizedName: front.localizedName,
                        runningApp: front)
        }
        guard let app else { return nil }
        return Info(bundleIdentifier: app.bundleIdentifier,
                    localizedName: app.localizedName,
                    runningApp: app)
    }
}
