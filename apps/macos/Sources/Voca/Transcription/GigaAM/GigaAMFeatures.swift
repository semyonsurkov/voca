// Волна в лог-мел-спектрограмму: ровно то, что ждёт энкодер GigaAM.
//
// Самое хрупкое место всего распознавания. Расхождение с эталоном здесь даёт
// на выходе не «чуть хуже», а бессмыслицу, поэтому расчёт повторяет
// питоновский giga_core.py шаг в шаг, и менять его без сверки на записях
// нельзя.
//
// Преобразование Фурье считается умножением на заранее посчитанную матрицу
// синусов и косинусов. Длина окна 320 не степень двойки, готовые быстрые
// преобразования её не любят, а матрица проста и на таком размере достаточно
// быстра.
//
// Перенесено из проекта «Писарь» (github.com/moznoazachem/giga-pisar, MIT,
// Copyright (c) 2026 moznoazachem).

import Accelerate
import Foundation

struct GigaAMFeatureConfig: Sendable, Equatable {
    var sampleRate = AudioFormat.sampleRate
    var melCount = 64
    /// Длина окна и размер преобразования это одно число.
    ///
    /// В yaml модели они лежат раздельно (`n_fft` и `win_length`), но код
    /// накладывает окно на кадр поэлементно и при разных значениях читал бы
    /// окно за границей. У GigaAM v3 оба равны 320; чтение yaml обязано
    /// отказать вслух, если они когда-нибудь разойдутся.
    var fftSize = 320
    var hopLength = 160
}

struct GigaAMFeatures: Sendable {
    let config: GigaAMFeatureConfig

    private let frequencyCount: Int
    private let window: [Float]
    private let cosineTable: [Float]  // [fftSize × frequencyCount]
    private let sineTable: [Float]  // [fftSize × frequencyCount]
    private let filterbank: [Float]  // [frequencyCount × melCount]

    init(_ config: GigaAMFeatureConfig) {
        self.config = config
        frequencyCount = config.fftSize / 2 + 1

        // Периодическое окно Ханна, как torch.hann_window.
        window = (0..<config.fftSize).map {
            0.5 - 0.5 * cosf(2.0 * Float.pi * Float($0) / Float(config.fftSize))
        }

        var cosines = [Float](repeating: 0, count: config.fftSize * frequencyCount)
        var sines = [Float](repeating: 0, count: config.fftSize * frequencyCount)
        for sample in 0..<config.fftSize {
            for bin in 0..<frequencyCount {
                let angle = 2.0 * Double.pi * Double(bin) * Double(sample) / Double(config.fftSize)
                cosines[sample * frequencyCount + bin] = Float(cos(angle))
                sines[sample * frequencyCount + bin] = Float(-sin(angle))
            }
        }
        cosineTable = cosines
        sineTable = sines

        filterbank = Self.melFilterbank(
            frequencyCount: frequencyCount,
            minimumHz: 0,
            maximumHz: Double(config.sampleRate) / 2,
            melCount: config.melCount,
            sampleRate: config.sampleRate)
    }

    /// Сколько кадров даст запись такой длины.
    ///
    /// Единственный источник числа кадров: `compute` считает по нему же, а не
    /// по своей формуле. Раньше эти два счёта расходились полями конфигурации,
    /// и размер тензора для onnxruntime мог не совпасть с реально посчитанным.
    ///
    /// Явная защита по длине обязательна: у Swift целочисленное деление
    /// округляет к нулю, а у питоновского оригинала вниз, поэтому запись
    /// короче окна давала здесь один кадр вместо нуля, и разбор кадра читал
    /// за границей массива.
    func frameCount(forSamples samples: Int) -> Int {
        guard samples >= config.fftSize else { return 0 }
        return (samples - config.fftSize) / config.hopLength + 1
    }

    /// Волна в признаки `[melCount × кадры]`, разложенные подряд по строкам.
    func compute(_ wave: [Float]) -> (values: [Float], frames: Int) {
        let samples = wave
        let frames = frameCount(forSamples: samples.count)
        if frames == 0 { return ([], 0) }

        var windowed = [Float](repeating: 0, count: frames * config.fftSize)
        for frame in 0..<frames {
            let offset = frame * config.hopLength
            for position in 0..<config.fftSize {
                windowed[frame * config.fftSize + position] = samples[offset + position] * window[position]
            }
        }

        var real = [Float](repeating: 0, count: frames * frequencyCount)
        var imaginary = [Float](repeating: 0, count: frames * frequencyCount)
        Self.multiply(windowed, cosineTable, into: &real, rows: frames, inner: config.fftSize, columns: frequencyCount)
        Self.multiply(
            windowed, sineTable, into: &imaginary, rows: frames, inner: config.fftSize, columns: frequencyCount)

        // Мощность: re² + im².
        var power = [Float](repeating: 0, count: frames * frequencyCount)
        vDSP_vsq(real, 1, &power, 1, vDSP_Length(frames * frequencyCount))
        vDSP_vsq(imaginary, 1, &imaginary, 1, vDSP_Length(frames * frequencyCount))
        vDSP_vadd(power, 1, imaginary, 1, &power, 1, vDSP_Length(frames * frequencyCount))

        var mel = [Float](repeating: 0, count: frames * config.melCount)
        Self.multiply(power, filterbank, into: &mel, rows: frames, inner: frequencyCount, columns: config.melCount)

        // Логарифм с обрезкой, как в оригинале.
        for i in 0..<mel.count { mel[i] = logf(min(max(mel[i], 1e-9), 1e9)) }

        // Энкодер ждёт [1, melCount, кадры], поэтому раскладка переворачивается.
        var output = [Float](repeating: 0, count: config.melCount * frames)
        for frame in 0..<frames {
            for mel_ in 0..<config.melCount {
                output[mel_ * frames + frame] = mel[frame * config.melCount + mel_]
            }
        }
        return (output, frames)
    }

    /// Шкала мелов в варианте htk: именно он стоит по умолчанию у оригинала.
    private static func hzToMel(_ hz: Double) -> Double { 2595.0 * log10(1.0 + hz / 700.0) }
    private static func melToHz(_ mel: Double) -> Double { 700.0 * (pow(10.0, mel / 2595.0) - 1.0) }

    /// Треугольные фильтры, как в torchaudio.functional.melscale_fbanks с norm=None.
    private static func melFilterbank(
        frequencyCount: Int,
        minimumHz: Double,
        maximumHz: Double,
        melCount: Int,
        sampleRate: Int
    ) -> [Float] {
        let top = Double(sampleRate / 2)
        let allFrequencies = (0..<frequencyCount).map { top * Double($0) / Double(frequencyCount - 1) }
        let minimumMel = hzToMel(minimumHz)
        let maximumMel = hzToMel(maximumHz)
        let points = (0..<(melCount + 2)).map {
            melToHz(minimumMel + (maximumMel - minimumMel) * Double($0) / Double(melCount + 1))
        }
        var gaps = [Double](repeating: 0, count: melCount + 1)
        for i in 0..<(melCount + 1) { gaps[i] = points[i + 1] - points[i] }

        var bank = [Float](repeating: 0, count: frequencyCount * melCount)
        for frequency in 0..<frequencyCount {
            for mel in 0..<melCount {
                let rising = -(points[mel] - allFrequencies[frequency]) / gaps[mel]
                let falling = (points[mel + 2] - allFrequencies[frequency]) / gaps[mel + 1]
                bank[frequency * melCount + mel] = Float(max(0.0, min(rising, falling)))
            }
        }
        return bank
    }

    /// Умножение матриц `[rows × inner] * [inner × columns]`.
    ///
    /// vDSP_mmul, а не cblas_sgemm из оригинала: cblas-интерфейс Accelerate
    /// объявлен устаревшим с macOS 13.3 и тянет за собой флаги новых заголовков
    /// LAPACK. Обе функции считают одно и то же произведение, совпадение выхода
    /// проверено сверкой признаков на контрольной записи.
    private static func multiply(
        _ left: [Float],
        _ right: [Float],
        into result: inout [Float],
        rows: Int,
        inner: Int,
        columns: Int
    ) {
        vDSP_mmul(
            left, 1, right, 1, &result, 1,
            vDSP_Length(rows), vDSP_Length(columns), vDSP_Length(inner))
    }
}
