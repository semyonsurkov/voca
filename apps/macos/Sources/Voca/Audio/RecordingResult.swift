import Foundation

struct RecordingResult {
    let audioData: Data
    let duration: TimeInterval
    let hasSpeech: Bool
    /// Начало записи, на которое пришёлся стартовый сигнал. Вырезается перед
    /// распознаванием, иначе сигнал попадёт в звук для модели.
    var leadingTrimSeconds: TimeInterval = 0
}
