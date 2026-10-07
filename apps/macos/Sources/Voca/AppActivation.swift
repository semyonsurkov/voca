import AppKit

extension NSApplication {
    /// Активация под показ окна. Политика меняется до активации: приложение
    /// без иконки в Доке активируется по просьбе из флоу-бара или строки меню
    /// не всегда, и окно оставалось за чужими окнами без иконки в Доке.
    @MainActor
    func activateShowingWindow() {
        if Preferences.shared.showAppInTaskbar {
            setActivationPolicy(.regular)
        }
        activate()
    }
}
