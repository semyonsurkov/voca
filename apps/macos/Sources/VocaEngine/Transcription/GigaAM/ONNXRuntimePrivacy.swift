// ONNX Runtime по умолчанию собирает телеметрию Microsoft: пишет базу
// `~/Library/Application Support/Microsoft/DeveloperTools/.onnxruntime/onnxruntime.db`
// и временный `mat-debug-<pid>.log`, а при неудаче может отправить её по сети.
// Приложение и движок обещают не ходить наружу и не писать ничего, кроме
// перечисленного в карте данных, поэтому телеметрия выключается до первого
// обращения к рантайму.

import Foundation

enum ONNXRuntimePrivacy {
    /// Вызывается до загрузки GigaAM. Переменная читается рантаймом при
    /// создании окружения ONNX, поэтому порядок важен: после загрузки модели
    /// она уже не подействует.
    static func disableTelemetry() {
        setenv("ORT_DISABLE_TELEMETRY", "1", 1)
    }
}
