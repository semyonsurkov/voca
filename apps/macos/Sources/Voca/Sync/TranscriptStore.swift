import Foundation
import SwiftData

/// SwiftData model for local transcript history.
/// Replaces localStorage `voca_local_transcript_history` from the Tauri app.
@Model
final class TranscriptEntry {
    var id: String
    var transcript: String
    var wordCount: Int
    var characterCount: Int
    var durationSeconds: Double
    var transcriptionMode: String    // "online" | "offline"
    var recognitionLanguage: String  // "auto" | "ru" | "en" | ...
    var targetApp: String?
    var createdAt: Date
    var audioFilePath: String?
    var hasAudioFile: Bool

    init(
        id: String = UUID().uuidString,
        transcript: String,
        wordCount: Int,
        characterCount: Int,
        durationSeconds: Double,
        transcriptionMode: String = "online",
        recognitionLanguage: String = "auto",
        targetApp: String? = nil,
        createdAt: Date = Date(),
        audioFilePath: String? = nil,
        hasAudioFile: Bool = false
    ) {
        self.id = id
        self.transcript = transcript
        self.wordCount = wordCount
        self.characterCount = characterCount
        self.durationSeconds = durationSeconds
        self.transcriptionMode = transcriptionMode
        self.recognitionLanguage = recognitionLanguage
        self.targetApp = targetApp
        self.createdAt = createdAt
        self.audioFilePath = audioFilePath
        self.hasAudioFile = hasAudioFile
    }

    static func create(
        from text: String,
        duration: Double,
        mode: String = "online",
        language: String = "auto",
        targetApp: String? = nil
    ) -> TranscriptEntry {
        let words = text.split(separator: " ").count
        return TranscriptEntry(
            transcript: text,
            wordCount: words,
            characterCount: text.count,
            durationSeconds: duration,
            transcriptionMode: mode,
            recognitionLanguage: language,
            targetApp: targetApp
        )
    }
}
