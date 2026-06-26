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

}
