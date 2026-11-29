import Foundation

/// Язык, на котором человек диктует. Живёт в движке, а не в настройках:
/// распознавание задаёт язык модели, и одному и тому же перечислению нужны
/// и приложение, и исполняемый файл движка.
enum RecognitionLanguage: String, CaseIterable, Sendable {
    case auto, ru, en, de, fr, es

    var displayName: String {
        switch self {
        case .auto: return "Авто"
        case .ru: return "Русский"
        case .en: return "English"
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .es: return "Español"
        }
    }

    var languageCode: String? {
        self == .auto ? nil : rawValue
    }
}
