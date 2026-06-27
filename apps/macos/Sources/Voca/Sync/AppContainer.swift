import SwiftData

/// Single shared ModelContainer — used by DictationModel (writes) and HistoryView (reads via @Query).
enum AppContainer {
    static let shared: ModelContainer = {
        do {
            return try ModelContainer(for: TranscriptEntry.self)
        } catch {
            fatalError("SwiftData init failed: \(error)")
        }
    }()
}
