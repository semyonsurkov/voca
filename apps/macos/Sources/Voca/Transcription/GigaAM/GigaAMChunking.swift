// Нарезка длинной записи на куски по паузам.
//
// GigaAM берёт за раз не больше своего предела, а диктовка длиннее предела
// возможна. Резать по времени нельзя: разрез посреди слова теряет его целиком,
// поэтому точки разреза ищутся в серединах пауз.
//
// Чтение и запись WAV здесь не переносятся: у Voca для этого уже есть
// `RecordingResult.wavData` и загрузка через `AudioFileLoader`.
//
// Перенесено из проекта «Писарь» (github.com/moznoazachem/giga-pisar, MIT,
// Copyright (c) 2026 moznoazachem).

import Foundation

enum GigaAMChunking {
    /// Середины пауз, то есть кандидаты в точки разреза. Повторяет
    /// silencedetect из ffmpeg: тише порога дольше заданного времени.
    static func silenceMidpoints(
        _ samples: [Float],
        sampleRate: Int,
        noiseDb: Float = -35,
        minimumSeconds: Double = 0.3
    ) -> [Double] {
        let threshold = powf(10.0, noiseDb / 20.0)
        let minimumRun = Int(minimumSeconds * Double(sampleRate))
        var midpoints: [Double] = []
        var runStart = -1

        for index in 0..<samples.count {
            if abs(samples[index]) < threshold {
                if runStart < 0 { runStart = index }
            } else if runStart >= 0 {
                if index - runStart >= minimumRun {
                    midpoints.append(Double(runStart + index) / 2.0 / Double(sampleRate))
                }
                runStart = -1
            }
        }
        return midpoints
    }

    /// Ближе этого к началу куска резать нельзя: частые паузы в начале фразы
    /// иначе нарезали бы огрызки по несколько секунд.
    static let minimumChunkSeconds = 3.0

    /// Границы кусков: каждый не длиннее предела, разрез идёт по последней
    /// паузе перед пределом. Пауз может не быть вовсе, тогда режется по
    /// пределу, потому что отдать модели кусок длиннее её предела нельзя.
    static func bounds(
        totalSeconds: Double,
        silenceMidpoints: [Double],
        maximumChunkSeconds: Double
    ) -> [(start: Double, end: Double)] {
        var result: [(start: Double, end: Double)] = []
        var position = 0.0
        while totalSeconds - position > maximumChunkSeconds {
            let candidates = silenceMidpoints.filter {
                $0 > position + minimumChunkSeconds && $0 <= position + maximumChunkSeconds
            }
            let cut = candidates.last ?? (position + maximumChunkSeconds)
            result.append((position, cut))
            position = cut
        }
        result.append((position, totalSeconds))
        return result
    }
}
