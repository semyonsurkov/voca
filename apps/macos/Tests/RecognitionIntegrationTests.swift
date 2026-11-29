import AudioCommon
import NemotronStreamingASR
import XCTest

@MainActor
final class RecognitionIntegrationTests: XCTestCase {
    func testParakeetTranscribesRussianWithoutBlockingMainActor() async throws {
        try await verifyBatchRecognition(.parakeetV3)
    }

    func testQwenTranscribesRussianWithoutBlockingMainActor() async throws {
        try await verifyBatchRecognition(.qwen06b)
    }

    func testStreamingEngineTranscribesRussianRecording() async throws {
        let directory = try HuggingFaceDownloader.getCacheDirectory(for: NemotronMLXVariant.int5.modelId)
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent("model.safetensors").path) else {
            throw XCTSkip("Streaming model is not installed")
        }
        let model = try await NemotronStreamingASRMLXModel.fromPretrained(variant: .int5)
        let engine = StreamingRecognitionEngine()
        try await engine.start(model: model, language: "auto")
        let audio = try AudioFileLoader.load(url: fixtureURL(), targetSampleRate: 16_000)
        var updates: [StreamingRecognitionUpdate] = []
        let chunkSize = 8_000
        for offset in stride(from: 0, to: audio.count, by: chunkSize) {
            let chunk = CapturedAudioChunk(
                samples: Array(audio[offset..<min(offset + chunkSize, audio.count)]), sampleRate: 16_000, hostTime: nil)
            updates += try await engine.push(chunk)
        }
        updates += try await engine.finish()
        let text = updates.map(\.text).joined(separator: " ").lowercased()
        XCTAssertTrue(text.contains("провер"), "Streaming recognition did not preserve the spoken word")
    }

    private func verifyBatchRecognition(_ model: RecognitionModel) async throws {
        let directory = try HuggingFaceDownloader.getCacheDirectory(for: model.modelId)
        guard ModelIntegrity.isComplete(model, in: directory) else {
            throw XCTSkip("Batch model is not installed")
        }
        let engine = RecognitionEngine()
        try await engine.load(model, offline: true, progress: { _ in })
        let audio = try Data(contentsOf: fixtureURL())
        let clock = ContinuousClock()
        let pulse = Task { @MainActor in
            try await Task.sleep(for: .milliseconds(50))
            return clock.now
        }
        let text = try await engine.transcribe(audioData: audio, model: model, language: .ru, terms: "")
        let completed = clock.now
        let pulseTime = try await pulse.value
        await engine.unload()
        XCTAssertLessThan(pulseTime, completed, "The main actor was blocked during recognition")
        XCTAssertTrue(text.lowercased().contains("провер"), "Recognition did not preserve the spoken word")
        XCTAssertGreaterThanOrEqual(text.split(separator: " ").count, 5)
    }

    private func fixtureURL() throws -> URL {
        try XCTUnwrap(Bundle(for: Self.self).url(forResource: "russian-dictation", withExtension: "wav"))
    }
}
