import Foundation

final class AudioRecordingBuffer: @unchecked Sendable {
    private let lock = NSLock()
    private var samples: [Float] = []
    private var chime: Range<Int>?

    func append(_ chunk: [Float]) {
        lock.withLock { samples.append(contentsOf: chunk) }
    }

    func markChime(seconds: TimeInterval, sampleRate: Int) {
        lock.withLock {
            let offset = samples.count
            chime = offset..<(offset + Int(seconds * Double(sampleRate)))
        }
    }

    func finish() -> [Float] {
        lock.withLock {
            if let chime, chime.lowerBound < samples.count {
                samples.removeSubrange(chime.lowerBound..<min(chime.upperBound, samples.count))
            }
            let result = samples
            samples = []
            self.chime = nil
            return result
        }
    }
}
