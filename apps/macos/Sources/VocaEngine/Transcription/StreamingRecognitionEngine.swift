import AudioCommon
import Foundation
import NemotronStreamingASR

actor StreamingRecognitionEngine {
    private var session: (any StreamingRecognitionSession)?
    private var gigaam: GigaAMV4StreamingSession?

    func prepareGigaAM(in directory: URL) throws {
        gigaam = try GigaAMV4StreamingSession(modelDirectory: directory)
    }

    func resetGigaAM() {
        gigaam?.reset()
    }

    func pushGigaAM(_ samples: [Float]) throws -> String {
        try gigaam?.push(samples) ?? ""
    }

    func finishGigaAM() throws -> String {
        defer { gigaam?.reset() }
        return try gigaam?.flush() ?? ""
    }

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
