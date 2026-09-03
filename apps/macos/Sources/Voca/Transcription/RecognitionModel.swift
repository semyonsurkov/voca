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
        }
    }

    var displayName: String {
        switch self {
        case .parakeetV3: return "Parakeet TDT 0.6B v3"
        case .qwen06b: return "Qwen3-ASR 0.6B"
        }
    }

    /// Ориентировочный размер на диске. Точный показывается по факту загрузки.
    var approximateSizeBytes: Int64 {
        switch self {
        case .parakeetV3: return 460 * 1024 * 1024
        case .qwen06b: return 700 * 1024 * 1024
        }
    }

    /// Во сколько раз быстрее реального времени по опубликованным замерам
    /// на Apple Silicon.
    var realTimeSpeedup: Int {
        switch self {
        case .parakeetV3: return 117
        case .qwen06b: return 70
        }
    }

    var languagesDescription: String {
        switch self {
        case .parakeetV3: return "25 европейских языков, включая русский"
        case .qwen06b: return "52 языка, включая русский"
        }
    }

    /// Чем модель отличается от остальных, одной фразой для настроек.
    var summary: String {
        switch self {
        case .parakeetV3: return "Самая быстрая, считает на Neural Engine"
        case .qwen06b: return "Точнее на речи, где русский смешан с английским"
        }
    }

    var manifestName: String {
        switch self {
        case .parakeetV3: return "parakeet-manifest"
        case .qwen06b: return "qwen-manifest"
        }
    }

    /// Каталог кеша, куда библиотека кладёт веса этой модели.
    var cacheDirectoryName: String {
        modelId.replacingOccurrences(of: "/", with: "--")
    }
}
