import Foundation

/// Orchestrates transcription: picks the provider/model, normalises text,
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

    func transcribe(recording: RecordingResult) async throws -> String {
        guard recording.hasSpeech else {
            throw TranscriptionError.silentRecording
        }

        let prefs = Preferences.shared

        if prefs.offlineMode {
            let text = try await LocalParakeetTranscriber.shared.transcribe(
                audioData: recording.audioData,
                language: prefs.recognitionLanguage.languageCode
            )
            return normalize(text)
        }

        let profile = prefs.selectedSpeechProfile

        // Parse profile: "provider:model"
        let parts = profile.split(separator: ":", maxSplits: 1).map(String.init)
        let provider = parts.first ?? "groq"
        let model = parts.count > 1 ? parts[1] : ProviderKeys.Provider.groq.defaultModel

        switch provider {
        case "groq":
            return try await transcribeWithGroq(
                recording: recording,
                model: model,
                language: prefs.recognitionLanguage.languageCode
            )
        case "openai":
            return try await transcribeWithOpenAI(
                recording: recording,
                model: model,
                language: prefs.recognitionLanguage.languageCode
            )
        default:
            throw TranscriptionError.unknownProvider(provider)
        }
    }

    // MARK: - Providers

    private func transcribeWithGroq(
        recording: RecordingResult,
        model: String,
        language: String?
    ) async throws -> String {
        guard let apiKey = ProviderKeys.get(.groq) else {
            throw TranscriptionError.noApiKey
        }
        let result = try await GroqTranscriber.transcribe(
            audioData: recording.audioData,
            model: model,
            language: language,
            apiKey: apiKey
        )
        return normalize(result.text)
    }

    private func transcribeWithOpenAI(
        recording: RecordingResult,
        model: String,
        language: String?
    ) async throws -> String {
        guard let apiKey = ProviderKeys.get(.openai) else {
            throw TranscriptionError.noApiKey
        }
        // OpenAI uses the same API shape as Groq — only the host differs
        let result = try await GroqTranscriber.transcribe(
            audioData: recording.audioData,
            model: model,
            language: language,
            apiKey: apiKey,
            endpoint: GroqTranscriber.openAIEndpoint
        )
        return normalize(result.text)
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
