import ServiceManagement

/// Thin wrapper around `SMAppService.mainApp` — registers/unregisters Voca
/// as a Login Item. The system service is the source of truth; `Preferences
/// .launchAtLogin` is only a cached mirror for the Settings UI.
enum LaunchAtLogin {
    static var isEnabled: Bool {
        SMAppService.mainApp.status == .enabled
    }

    static func set(_ enabled: Bool) throws {
        if enabled {
            try SMAppService.mainApp.register()
        } else {
            try SMAppService.mainApp.unregister()
        }
    }
}
