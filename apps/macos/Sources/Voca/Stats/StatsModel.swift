import Foundation
import SwiftData

/// Phase 3 placeholder — local and cloud usage statistics.
@MainActor
@Observable
final class StatsModel {
    static let shared = StatsModel()
    private init() {}

    var wordsToday: Int = 0
    var requestsToday: Int = 0
    var totalWords: Int = 0
    var totalCharacters: Int = 0
    var totalRecordingSeconds: Double = 0
    var topApps: [(name: String, count: Int)] = []

    // TODO(Phase 3): aggregate from SwiftData; cloud stats from Supabase triggers
}
