// Идентификаторы весов и параметры декодирования, общие для приложения и
// инструмента замера.
//
// Отдельным файлом, потому что замер обязан мерить ровно ту конфигурацию,
// которая стоит у людей. Держать эти значения двумя копиями значит однажды
// поменять квантизацию или ограничители повторов в приложении и не заметить,
// что замер после этого описывает несуществующую настройку.

import Foundation
@preconcurrency import Qwen3ASR

enum RecognitionDefaults {
    /// Пятибитный вариант Qwen, а не четырёхбитный по умолчанию у библиотеки:
    /// четыре бита дают 2,20% ошибок против 2,37% у Parakeet, то есть выигрыш
    /// в пределах шума, а пять бит дают 1,74%.
    static let qwenModelId = "mlx-community/Qwen3-ASR-0.6B-5bit"
    static let parakeetModelId = "aufklarer/Parakeet-TDT-v3-CoreML-INT8-30s"

    /// Параметры декодирования Qwen.
    ///
    /// Ограничители повторов по умолчанию выключены, и жадное декодирование
    /// срывается в бесконечный слог: наблюдалось «Ололололо…» на всю длину
    /// вывода. Библиотека включает защиту сама только на записях длиннее
    /// пятнадцати секунд, а срыв бывает и на коротких.
    static func qwenOptions(language: String?, context: String?) -> Qwen3DecodingOptions {
        var options = Qwen3DecodingOptions()
        options.language = language
        options.context = context
        options.repetitionPenalty = 1.15
        options.noRepeatNgramSize = 3
        return options
    }
}
