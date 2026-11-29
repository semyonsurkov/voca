import Foundation

enum TranscriptionError: LocalizedError, Equatable {
    case localModelUnavailable(String)
    case modelNotDownloaded
    case modelIntegrityFailed(String)
    case modelManifestUnavailable(String)
    case modelHasUnexpectedFiles(String)
    case silentRecording

    var errorDescription: String? {
        let locale = LocalizationManager.currentLocale
        switch self {
        case .localModelUnavailable(let message):
            return String(localized: "Не удалось запустить локальное распознавание: \(message)", locale: locale)
        case .modelIntegrityFailed(let files):
            return String(
                localized:
                    "Файлы модели распознавания не совпали с контрольными суммами (\(files)). Модель удалена, загрузите её заново.",
                locale: locale)
        case .modelHasUnexpectedFiles(let files):
            return String(
                localized:
                    "В каталоге модели распознавания лежат посторонние файлы (\(files)). Модель не тронута, удалите лишнее и повторите.",
                locale: locale)
        case .modelManifestUnavailable(let reason):
            return String(
                localized:
                    "Сборка не может проверить модель распознавания: \(reason). Соберите приложение заново по docs/install.md.",
                locale: locale)
        case .modelNotDownloaded:
            return String(localized: "Модель не загружена. Загрузите её в настройках.", locale: locale)
        case .silentRecording:
            return String(localized: "Речь не обнаружена.", locale: locale)
        }
    }
}
