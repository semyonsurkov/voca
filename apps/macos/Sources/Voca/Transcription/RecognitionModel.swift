import Foundation

/// Модели распознавания, доступные пользователю.
///
/// Единственное место, где перечислены модели: добавление новой стоит записи
/// здесь плюс манифеста контрольных сумм в `Resources`. Интерфейс настроек,
/// проверка целостности и загрузка читают это перечисление, а не знают про
/// модели по отдельности.
enum RecognitionModel: String, CaseIterable, Identifiable, Sendable, ModelIntegrity.Manifested {
    /// Быстрая модель на Neural Engine, стоит по умолчанию.
    case parakeetV3
    /// Точнее на смешанной речи, считает на GPU через MLX.
    case qwen06b
    /// Самая быстрая на русском, ставит пунктуацию и заглавные сама.
    /// Работает не через speech-swift, а своим инференсом на onnxruntime.
    case gigaamV3

    static let `default` = RecognitionModel.parakeetV3

    var id: String { rawValue }

    /// Идентификатор репозитория с весами. Для Qwen взят пятибитный вариант
    /// от mlx-community, а не четырёхбитный по умолчанию у библиотеки:
    /// четыре бита дают 2,20% ошибок против 2,37% у Parakeet, то есть
    /// выигрыш в пределах шума, а пять бит дают 1,74%.
    var modelId: String {
        switch self {
        case .parakeetV3: return "aufklarer/Parakeet-TDT-v3-CoreML-INT8-30s"
        case .qwen06b: return "mlx-community/Qwen3-ASR-0.6B-5bit"
        // Не репозиторий HuggingFace: веса приходят архивом с релиза,
        // каталогом распоряжается GigaAMInstall.
        case .gigaamV3: return GigaAMInstall.directoryName
        }
    }

    var displayName: String {
        switch self {
        case .parakeetV3: return "Parakeet TDT 0.6B v3"
        case .qwen06b: return "Qwen3-ASR 0.6B"
        case .gigaamV3: return "GigaAM v3"
        }
    }

    /// Ориентировочный размер на диске. Точный показывается по факту загрузки.
    var approximateSizeBytes: Int64 {
        switch self {
        case .parakeetV3: return 460 * 1024 * 1024
        case .qwen06b: return 700 * 1024 * 1024
        case .gigaamV3: return 325 * 1024 * 1024
        }
    }

    /// Во сколько раз быстрее реального времени по опубликованным замерам
    /// на Apple Silicon.
    var realTimeSpeedup: Int {
        switch self {
        case .parakeetV3: return 117
        case .qwen06b: return 70
        // Замер на контрольной записи: 0.07 с на 5.44 с речи.
        case .gigaamV3: return 80
        }
    }

    var languagesDescription: String {
        switch self {
        case .parakeetV3: return "25 европейских языков, включая русский"
        case .qwen06b: return "52 языка, включая русский"
        case .gigaamV3: return "русский; английские вкрапления, но не сплошная английская речь"
        }
    }

    /// Чем модель отличается от остальных, одной фразой для настроек.
    var summary: String {
        switch self {
        case .parakeetV3: return "Самая быстрая, считает на Neural Engine"
        case .qwen06b: return "Точнее на речи, где русский смешан с английским"
        case .gigaamV3: return "Самая быстрая на русском, сама ставит пунктуацию и заглавные"
        }
    }

    /// Как передать выбранный язык именно этой модели.
    ///
    /// Языковая подсказка устроена у моделей по-разному, и одно правило на
    /// всех даёт либо потерю иноязычных слов, либо путаницу близких языков.
    /// Наблюдалось и то и другое: с жёстким `ru` из «Qwen» получалось «КВН»,
    /// а без подсказки вовсе русская речь распознавалась украинской.
    func languageSteering(for language: RecognitionLanguage) -> String? {
        guard let code = language.languageCode else { return nil }
        switch self {
        case .parakeetV3:
            // Один язык, а не список. Список маскирует декодер под оба языка
            // сразу, и на пробе это заметно ухудшило разбор русской речи.
            // Латинские термины при этом страдают: мягкой подсказки у модели
            // нет, только маска, и это известный размен.
            return code
        case .qwen06b:
            // Подсказка уходит в промпт текстом «language <код>» и ничего не
            // запрещает, поэтому список не нужен и не поддерживается.
            return code
        case .gigaamV3:
            // Модель обучена на русском и входа для языка не имеет.
            return nil
        }
    }

    /// Подсказка терминов для модели.
    ///
    /// Только список слов, без указаний. Этот вход предназначен для
    /// смещения распознавания к нужной лексике, а не для команд: когда
    /// сюда клали инструкцию, модель принимала её за текст и выдавала
    /// расшифровкой саму инструкцию.
    ///
    /// Пунктуацию модель ставит сама, просить её не нужно.
    func contextPrompt(terms: String) -> String? {
        switch self {
        case .parakeetV3, .gigaamV3:
            return nil
        case .qwen06b:
            let cleaned = terms.trimmingCharacters(in: .whitespacesAndNewlines)
            return cleaned.isEmpty ? nil : cleaned
        }
    }

    /// Ставит ли модель пунктуацию и заглавные сама.
    ///
    /// От этого зависит живой ввод. Потоковая модель печатает поток без
    /// пунктуации, и если уточняющий проход возвращает текст с пунктуацией и
    /// заглавными, разница выходит больше самого текста: правка такого
    /// размера в чужом поле промахивается, а поле остаётся с худшим
    /// вариантом. С такими моделями текст вставляется разом после диктовки.
    var punctuatesTranscript: Bool {
        switch self {
        case .parakeetV3, .qwen06b: return false
        case .gigaamV3: return true
        }
    }

    /// Принимает ли модель подсказку терминов.
    ///
    /// У Parakeet и GigaAM входа для контекстной подсказки нет вовсе, и
    /// настройки обязаны говорить об этом прямо: иначе человек заполняет
    /// словарь и ждёт от него действия, которого не будет.
    var supportsTerms: Bool {
        switch self {
        case .parakeetV3, .gigaamV3: return false
        case .qwen06b: return true
        }
    }

    var manifestName: String {
        switch self {
        case .parakeetV3: return "parakeet-manifest"
        case .qwen06b: return "qwen-manifest"
        case .gigaamV3: return "gigaam-manifest"
        }
    }

    /// Каталог кеша, куда библиотека кладёт веса этой модели.
    var cacheDirectoryName: String {
        modelId.replacingOccurrences(of: "/", with: "--")
    }

    /// Работает ли модель своим инференсом вместо speech-swift.
    ///
    /// Отличает не саму модель, а путь: загрузка весов, каталог и подъём
    /// в память у своего инференса устроены иначе, и вызывающий код обязан
    /// выбрать нужный.
    var usesOwnRuntime: Bool {
        switch self {
        case .parakeetV3, .qwen06b: return false
        case .gigaamV3: return true
        }
    }
}
