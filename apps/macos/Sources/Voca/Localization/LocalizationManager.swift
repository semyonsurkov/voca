import Foundation
import SwiftUI

/// Single source of truth for the active interface language.
/// Drives both the SwiftUI environment (`.environment(\.locale,)`, for the
/// String Catalog) and strings produced outside views (model errors,
/// status text) via `LocalizationManager.shared.locale`.
@MainActor
final class LocalizationManager: ObservableObject {
    static let shared = LocalizationManager()

    @Published var language: AppLanguage {
        didSet { Self.storeCurrentLanguage(language) }
    }

    private init() {
        let initial = Preferences.shared.language
        language = initial
        Self.storeCurrentLanguage(initial)
    }

    var locale: Locale { Locale(identifier: language.rawValue) }

    func setLanguage(_ lang: AppLanguage) {
        guard lang != language else { return }
        language = lang
        Preferences.shared.language = lang
    }

    // MARK: - Cross-actor read for model-produced strings
    //
    // `LocalizedError.errorDescription` on plain (non-actor) error enums is a
    // nonisolated protocol requirement, so it can't read the MainActor
    // `shared` singleton directly under Swift 6 strict concurrency. Mirror
    // the active language into a lock-protected static instead — same
    // pattern `GlobalHotkey` uses for its cross-thread state.
    private nonisolated static let lock = NSLock()
    private nonisolated(unsafe) static var storedLanguage = AppLanguage.ru

    private static func storeCurrentLanguage(_ lang: AppLanguage) {
        lock.lock()
        storedLanguage = lang
        lock.unlock()
    }

    /// Safe to call from any thread/actor — the locale currently active for
    /// the interface, for model/error code that runs off the main actor.
    nonisolated static var currentLocale: Locale {
        lock.lock()
        defer { lock.unlock() }
        return Locale(identifier: storedLanguage.rawValue)
    }
}
