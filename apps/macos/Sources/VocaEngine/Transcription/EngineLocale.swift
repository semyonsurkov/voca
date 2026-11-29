import Foundation

/// Язык интерфейса для строк, которые движок собирает сам: ошибки модели и
/// отказа микрофона.
///
/// Настройками и переключением языка распоряжается приложение, а движку нужен
/// только готовый `Locale`, причём с любого потока: `errorDescription` у
/// `LocalizedError` объявлен вне актора. Поэтому значение хранится под замком,
/// а приложение выставляет его при смене языка.
enum EngineLocale {
    private nonisolated static let lock = NSLock()
    private nonisolated(unsafe) static var stored = Locale(identifier: "ru")

    static var current: Locale {
        lock.lock()
        defer { lock.unlock() }
        return stored
    }

    static func set(_ locale: Locale) {
        lock.lock()
        stored = locale
        lock.unlock()
    }
}
