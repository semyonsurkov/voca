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
    // `shared` singleton directly under Swift 6 strict concurrency. The active
    // language therefore lives in `EngineLocale`, a lock-protected static that
    // the app writes here and model/error code reads from any thread.
    private static func storeCurrentLanguage(_ lang: AppLanguage) {
        // Язык хранится в движке под замком: тот же `Locale` нужен строкам
        // ошибок вне главного актора, и второе зеркало здесь пришлось бы
        // держать синхронным вручную.
        EngineLocale.set(Locale(identifier: lang.rawValue))
    }

    /// Safe to call from any thread/actor — the locale currently active for
    /// the interface, for model/error code that runs off the main actor.
    nonisolated static var currentLocale: Locale { EngineLocale.current }
}
