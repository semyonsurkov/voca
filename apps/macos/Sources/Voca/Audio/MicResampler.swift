import AVFoundation
import os

/// Приводит буферы с микрофона к моно нужной частоты для потокового
/// распознавания.
///
/// Через AVAudioConverter, а не разбором `floatChannelData` руками: узел
/// входа отдаёт буферы в формате устройства, и он не обязан быть Float32
/// без чередования. Самодельный разбор молча возвращал пустоту на таком
/// формате, и живой ввод не захватывал ничего.
///
/// `@unchecked Sendable`: вызывается только из блока отвода, то есть с
/// одного аудиопотока, но замыкание отвода помечено `@Sendable`, поэтому
/// доступ дополнительно закрыт замком.
final class MicResampler: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let outputFormat: AVAudioFormat
    private let inputSampleRate: Double
    private let lock = NSLock()
    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "MicResampler")

    init?(from inputFormat: AVAudioFormat, targetSampleRate: Int) {
        guard inputFormat.channelCount > 0, inputFormat.sampleRate > 0 else { return nil }
        guard let output = AVAudioFormat(
            commonFormat: .pcmFormatFloat32,
            sampleRate: Double(targetSampleRate),
            channels: 1,
            interleaved: false
        ) else { return nil }
        guard let converter = AVAudioConverter(from: inputFormat, to: output) else { return nil }

        self.converter = converter
        self.outputFormat = output
        self.inputSampleRate = inputFormat.sampleRate
    }

    func samples(from buffer: AVAudioPCMBuffer) -> [Float]? {
        guard buffer.frameLength > 0 else { return nil }
        lock.lock()
        defer { lock.unlock() }

        let ratio = outputFormat.sampleRate / inputSampleRate
        let capacity = AVAudioFrameCount((Double(buffer.frameLength) * ratio).rounded(.up)) + 1
        guard let output = AVAudioPCMBuffer(pcmFormat: outputFormat, frameCapacity: capacity) else { return nil }

        var consumed = false
        var conversionError: NSError?
        let status = converter.convert(to: output, error: &conversionError) { _, outStatus in
            if consumed {
                outStatus.pointee = .noDataNow
                return nil
            }
            consumed = true
            outStatus.pointee = .haveData
            return buffer
        }

        if let conversionError {
            logger.error("Mic resample failed: \(conversionError.localizedDescription)")
            return nil
        }
        guard status != .error, output.frameLength > 0, let channel = output.floatChannelData?[0] else {
            return nil
        }
        return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
    }
}
