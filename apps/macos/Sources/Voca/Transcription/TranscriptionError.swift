import Foundation

enum TranscriptionError: LocalizedError, Equatable {
    #if !OFFLINE_ONLY
    // Случаи внешних провайдеров: в локальной сборке их код не компилируется,
    // а тексты ссылались бы на разделы настроек, которых в ней нет.
    case noApiKey
    case invalidResponse
    case apiError(statusCode: Int, body: String)
    case rateLimitExceeded
    case unknownProvider(String)
    #endif
    case localModelUnavailable(String)
    case modelIntegrityFailed(String)
    case modelManifestUnavailable(String)
    case modelHasUnexpectedFiles(String)
    case silentRecording

    var errorDescription: String? {
        let locale = LocalizationManager.currentLocale
        switch self {
        #if !OFFLINE_ONLY
        case .noApiKey:
            return String(localized: "API-ключ не настроен. Добавьте его в Настройки → Провайдеры.", locale: locale)
        case .invalidResponse:
            return String(localized: "Некорректный ответ от сервера.", locale: locale)
        case .apiError(let code, _):
            if code == 401 || code == 403 {
                return String(localized: "Сервис отклонил API-ключ. Проверьте ключ в настройках.", locale: locale)
            }
            if code == 429 {
                return String(localized: "Лимит запросов исчерпан. Попробуйте немного позже.", locale: locale)
            }
            return String(localized: "Сервис распознавания временно недоступен (код \(code)).", locale: locale)
        case .rateLimitExceeded:
            return String(localized: "Лимит Groq исчерпан. Добавьте ключ OpenAI для автоматического резерва или попробуйте позже.", locale: locale)
        case .unknownProvider(let name):
            return String(localized: "Неизвестный провайдер: \(name). Проверь настройки речевого профиля.", locale: locale)
        #endif
        case .localModelUnavailable(let message):
            return String(localized: "Не удалось запустить локальное распознавание: \(message)", locale: locale)
        case .modelIntegrityFailed(let files):
            return String(localized: "Файлы модели распознавания не совпали с контрольными суммами (\(files)). Модель удалена, загрузите её заново.", locale: locale)
        case .modelHasUnexpectedFiles(let files):
            return String(localized: "В каталоге модели распознавания лежат посторонние файлы (\(files)). Модель не тронута, удалите лишнее и повторите.", locale: locale)
        case .modelManifestUnavailable(let reason):
            return String(localized: "Сборка не может проверить модель распознавания: \(reason). Соберите приложение заново по docs/install.md.", locale: locale)
        case .silentRecording:
            return String(localized: "Речь не обнаружена.", locale: locale)
        }
    }
}
