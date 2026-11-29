import Foundation

/// Orchestrates transcription: runs the selected local model, normalises text,
/// and filters silent/junk results.
/// Port of useRecording.ts normalizeTranscriptText + transcription logic.
@MainActor
final class TranscriptionService {
    static let shared = TranscriptionService()
    private init() {}

    // MARK: - Junk phrases (port of useRecording.ts:227-239)
    private let junkPhrases: Set<String> = [
        "ok", "okay", "yes", "no", "sure", "hmm", "uh", "um",
        "спасибо", "да", "нет", "ок", "угу", "ага", "хм"
    ]
    private let minTextLength = 5

    // MARK: - Transcribe

    func transcribe(
        recording: RecordingResult,
        model: RecognitionModel,
        language: RecognitionLanguage,
        terms: String
    ) async throws -> String {
        guard recording.hasSpeech else {
            throw TranscriptionError.silentRecording
        }

        let text = try await SpeechRecognizer.shared.transcribe(
            audioData: recording.audioData,
            model: model,
            language: language,
            terms: terms,
            leadingTrimSeconds: recording.leadingTrimSeconds
        )
        return normalize(text)
    }

    // MARK: - Normalisation

    private func normalize(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)

        guard trimmed.count >= minTextLength else { return trimmed }

        let lower = trimmed.lowercased()
        if junkPhrases.contains(lower) { return trimmed }

        // Capitalise first letter
        var result = trimmed
        if let first = result.first, first.isLowercase {
            result = first.uppercased() + result.dropFirst()
        }

        return result
    }
}
