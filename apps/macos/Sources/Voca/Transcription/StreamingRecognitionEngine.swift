import AudioCommon
import NemotronStreamingASR

actor StreamingRecognitionEngine {
    private var session: (any StreamingRecognitionSession)?

    func start(model: NemotronStreamingASRMLXModel, language: String) throws {
        session = try model.makeStreamingSession(language: language)
    }

    func push(_ chunk: CapturedAudioChunk) throws -> [StreamingRecognitionUpdate] {
        guard let session else { return [] }
        return try session.push(chunk)
    }

    func finish() throws -> [StreamingRecognitionUpdate] {
        defer { session = nil }
        return try session?.finish() ?? []
    }
}
