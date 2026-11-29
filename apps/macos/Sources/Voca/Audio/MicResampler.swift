import AVFoundation
import os

/// Приводит фактический формат AVCapture к моно 16 кГц Float32, который
/// ожидают все движки распознавания.
final class MicResampler: @unchecked Sendable {
    private let converter: AVAudioConverter
    private let outputFormat: AVAudioFormat
    private let inputSampleRate: Double
    private let lock = NSLock()
    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "MicResampler")

    init?(from inputFormat: AVAudioFormat, targetSampleRate: Int) {
        guard inputFormat.channelCount > 0, inputFormat.sampleRate > 0,
            let output = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: Double(targetSampleRate),
                channels: 1,
                interleaved: false
            ),
            let converter = AVAudioConverter(from: inputFormat, to: output)
        else { return nil }
        self.converter = converter
        self.outputFormat = output
        self.inputSampleRate = inputFormat.sampleRate
    }

    /// Читает отсчёты прямо из блока данных буфера захвата и приводит их к моно
    /// нужной частоты.
    ///
    /// Через `CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer`, а не
    /// через `CMSampleBufferCopyPCMDataIntoAudioBufferList`: копирование
    /// возвращает `noErr` и при этом отдаёт сплошные нули, то есть тишину при
    /// исправном микрофоне. Наблюдалось дважды, оба раза стоило часов
    /// диагностики.
    func samples(from sampleBuffer: CMSampleBuffer) -> [Float]? {
        guard let description = CMSampleBufferGetFormatDescription(sampleBuffer),
            let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee,
            asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0,
            asbd.mBitsPerChannel == 32,
            let raw = directSamples(from: sampleBuffer)
        else { return nil }

        let channels = max(1, Int(asbd.mChannelsPerFrame))
        let mono: [Float]
        if channels == 1 {
            mono = raw
        } else {
            // Каналы сводятся усреднением: моделям нужен один.
            var mixed = [Float]()
            mixed.reserveCapacity(raw.count / channels)
            for frame in stride(from: 0, to: raw.count - channels + 1, by: channels) {
                var sum: Float = 0
                for channel in 0..<channels { sum += raw[frame + channel] }
                mixed.append(sum / Float(channels))
            }
            mono = mixed
        }

        guard asbd.mSampleRate != outputFormat.sampleRate else { return mono }
        return resampled(mono, from: asbd.mSampleRate)
    }

    /// Пересчитывает моно-поток в частоту моделей через `AVAudioConverter`.
    private func resampled(_ mono: [Float], from sampleRate: Double) -> [Float]? {
        guard
            let inputFormat = AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: sampleRate,
                channels: 1,
                interleaved: false
            ), let buffer = AVAudioPCMBuffer(pcmFormat: inputFormat, frameCapacity: AVAudioFrameCount(mono.count))
        else {
            return nil
        }
        buffer.frameLength = AVAudioFrameCount(mono.count)
        guard let channel = buffer.floatChannelData?[0] else { return nil }
        mono.withUnsafeBufferPointer { channel.update(from: $0.baseAddress!, count: mono.count) }
        return samples(from: buffer)
    }

    private func directSamples(from sampleBuffer: CMSampleBuffer) -> [Float]? {
        var blockBuffer: CMBlockBuffer?
        var list = AudioBufferList()
        let status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer,
            bufferListSizeNeededOut: nil,
            bufferListOut: &list,
            bufferListSize: MemoryLayout<AudioBufferList>.size,
            blockBufferAllocator: nil,
            blockBufferMemoryAllocator: nil,
            flags: kCMSampleBufferFlag_AudioBufferList_Assure16ByteAlignment,
            blockBufferOut: &blockBuffer
        )
        guard status == noErr, blockBuffer != nil else { return nil }

        // Блок данных удерживается до конца чтения: список буферов ссылается на
        // его память, и освобождение сразу после последнего упоминания дало бы
        // обращение к освобождённой памяти в оптимизированной сборке.
        return withExtendedLifetime(blockBuffer) { () -> [Float]? in
            withUnsafeMutablePointer(to: &list) { pointer -> [Float]? in
                let buffers = UnsafeMutableAudioBufferListPointer(pointer)
                guard let first = buffers.first, let data = first.mData else { return nil }
                let count = Int(first.mDataByteSize) / MemoryLayout<Float>.size
                guard count > 0 else { return nil }
                return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: Float.self), count: count))
            }
        }
    }

    func samples(from input: AVAudioPCMBuffer) -> [Float]? {
        guard input.frameLength > 0 else { return nil }
        lock.lock()
        defer { lock.unlock() }

        let ratio = outputFormat.sampleRate / inputSampleRate
        let capacity = AVAudioFrameCount((Double(input.frameLength) * ratio).rounded(.up)) + 1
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
            return input
        }

        if let conversionError {
            logger.error("Mic resample failed: \(conversionError.localizedDescription)")
            return nil
        }
        guard status != .error, output.frameLength > 0, let channel = output.floatChannelData?[0] else { return nil }
        return Array(UnsafeBufferPointer(start: channel, count: Int(output.frameLength)))
    }
}
