import Foundation
import SwiftData

/// SwiftData model for local transcript history.
/// Replaces localStorage `voca_local_transcript_history` from the Tauri app.
///
/// Аудио здесь не хранится намеренно: запись удаляется сразу после
/// распознавания, поэтому полей, ссылающихся на файл, в модели нет.
@Model
final class TranscriptEntry {
    var id: String
    var transcript: String
    var wordCount: Int
    var characterCount: Int
    var durationSeconds: Double
    // "online" встречается только в записях, сделанных до удаления онлайн-
    // провайдеров; поле не убрано, чтобы старые записи читались без миграции.
    var transcriptionMode: String
    var recognitionLanguage: String  // "auto" | "ru" | "en" | ...
    var targetApp: String?
    var createdAt: Date

    init(
        id: String = UUID().uuidString,
        transcript: String,
        wordCount: Int,
        characterCount: Int,
        durationSeconds: Double,
        transcriptionMode: String = "offline",
        recognitionLanguage: String = "auto",
        targetApp: String? = nil,
        createdAt: Date = Date()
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
    }

    static func create(
        from text: String,
        duration: Double,
        language: String = "auto",
        targetApp: String? = nil
    ) -> TranscriptEntry {
        let words = text.split(separator: " ").count
        return TranscriptEntry(
            transcript: text,
            wordCount: words,
            characterCount: text.count,
            durationSeconds: duration,
            recognitionLanguage: language,
            targetApp: targetApp
        )
    }
}

/// Явная версия схемы вместо выведенной.
///
/// Из модели уже удалялись поля `audioFilePath` и `hasAudioFile`, и SwiftData
/// справился облегчённой миграцией сам. Но выведенная миграция ничем не
/// закреплена: следующее изменение модели может её не пройти, и база уедет в
/// карантин вместо переноса. Версия даёт точку, от которой пишутся явные
/// стадии, когда они понадобятся.
enum VocaSchemaV1: VersionedSchema {
    static var versionIdentifier: Schema.Version { Schema.Version(1, 0, 0) }
    static var models: [any PersistentModel.Type] { [TranscriptEntry.self] }
}

enum VocaMigrationPlan: SchemaMigrationPlan {
    static var schemas: [any VersionedSchema.Type] { [VocaSchemaV1.self] }
    static var stages: [MigrationStage] { [] }
}
