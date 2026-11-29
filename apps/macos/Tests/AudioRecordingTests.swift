import AVFoundation
import XCTest

final class AudioRecordingTests: XCTestCase {
    func testChimeRemovalPreservesSpeechBeforeAndAfterTone() {
        let buffer = AudioRecordingBuffer()
        buffer.append([1, 2])
        buffer.markChime(seconds: 0.2, sampleRate: 10)
        buffer.append([9, 9, 3, 4])
        XCTAssertEqual(buffer.finish(), [1, 2, 3, 4])
    }

    func testReleaseDuringChimeClipsTrimToAvailableAudio() {
        let buffer = AudioRecordingBuffer()
        buffer.append([1])
        buffer.markChime(seconds: 1, sampleRate: 10)
        buffer.append([9, 9])
        XCTAssertEqual(buffer.finish(), [1])
    }

    func testNextRecordingDoesNotReusePreviousSamplesOrChime() {
        let buffer = AudioRecordingBuffer()
        buffer.markChime(seconds: 1, sampleRate: 10)
        buffer.append([9])
        _ = buffer.finish()
        buffer.append([1, 2, 3])
        XCTAssertEqual(buffer.finish(), [1, 2, 3])
    }

    func testSilenceIsNotClassifiedAsSpeech() {
        let detector = SpeechDetector()
        detector.feed(samples: Array(repeating: 0, count: 16_000), sampleRate: 16_000)
        XCTAssertFalse(detector.hasSpeech)
    }

    func testLowLevelNoiseIsNotClassifiedAsSpeech() {
        let detector = SpeechDetector()
        detector.feed(samples: (0..<16_000).map { $0.isMultiple(of: 2) ? 0.0001 : -0.0001 }, sampleRate: 16_000)
        XCTAssertFalse(detector.hasSpeech)
    }

    func testVoicedSignalIsRecognizedAfterQuietLeadIn() {
        let detector = SpeechDetector()
        detector.feed(samples: Array(repeating: 0, count: 8_000), sampleRate: 16_000)
        detector.feed(samples: (0..<16_000).map { Float(sin(Double($0) * 0.1)) * 0.2 }, sampleRate: 16_000)
        XCTAssertTrue(detector.hasSpeech)
    }

    func testWavCanBeDecodedBySystemAudioReader() throws {
        let samples: [Float] = [0, 0.5, -0.5, 1, -1]
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try RecordingResult.wavData(from: samples).write(to: url)
        let audio = try AVAudioFile(forReading: url)
        let buffer = try XCTUnwrap(
            AVAudioPCMBuffer(pcmFormat: audio.processingFormat, frameCapacity: AVAudioFrameCount(samples.count)))
        try audio.read(into: buffer)
        XCTAssertEqual(audio.processingFormat.sampleRate, 16_000)
        XCTAssertEqual(buffer.frameLength, AVAudioFrameCount(samples.count))
        let decoded = try XCTUnwrap(buffer.floatChannelData?[0])
        for index in samples.indices {
            XCTAssertEqual(decoded[index], samples[index], accuracy: 0.0001)
        }
    }

    func testWavClipsOutOfRangeSamplesWithoutOverflow() throws {
        let data = RecordingResult.wavData(from: [-2, 2])
        let negative = data[44..<46].withUnsafeBytes { $0.loadUnaligned(as: Int16.self) }
        let positive = data[46..<48].withUnsafeBytes { $0.loadUnaligned(as: Int16.self) }
        XCTAssertEqual(Int16(littleEndian: negative), -32767)
        XCTAssertEqual(Int16(littleEndian: positive), 32767)
    }

    func testResamplerConverts48kHzAudioTo16kHzMono() throws {
        let sourceFormat = try XCTUnwrap(
            AVAudioFormat(
                commonFormat: .pcmFormatFloat32,
                sampleRate: 48_000,
                channels: 1,
                interleaved: false
            ))
        let frameCount: AVAudioFrameCount = 4_800
        let source = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: sourceFormat, frameCapacity: frameCount))
        source.frameLength = frameCount
        let channel = try XCTUnwrap(source.floatChannelData?[0])
        for index in 0..<Int(frameCount) {
            channel[index] = sin(Float(index) * 0.1) * 0.25
        }

        let resampler = try XCTUnwrap(MicResampler(from: sourceFormat, targetSampleRate: 16_000))
        let converted = try XCTUnwrap(resampler.samples(from: source))
        XCTAssertGreaterThan(converted.count, 1_300)
        XCTAssertLessThanOrEqual(converted.count, 1_600)
        XCTAssertGreaterThan(converted.map { abs($0) }.max() ?? 0, 0.1)
    }
}
