import Foundation
import SwiftData
import os

/// Local usage statistics aggregated from SwiftData history.
@MainActor
@Observable
final class StatsModel {
    static let shared = StatsModel()
    private init() {}

    var wordsToday: Int = 0
    var requestsToday: Int = 0
    var totalWords: Int = 0
    var totalCharacters: Int = 0
    var totalRequests: Int = 0
    var totalRecordingSeconds: Double = 0
    var topApps: [TopApp] = []
    private(set) var errorMessage: String?

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "StatsModel")

    struct TopApp: Identifiable {
        let name: String
        let count: Int
        var id: String { name }
    }

    var hasData: Bool { totalRequests > 0 }

    var recordingTimeDisplay: String {
        let locale = LocalizationManager.shared.locale
        let total = Int(totalRecordingSeconds)
        let minutes = total / 60
        let seconds = total % 60
        return minutes > 0
            ? String(localized: "\(minutes) мин \(seconds) с", locale: locale)
            : String(localized: "\(seconds) с", locale: locale)
    }

    func refresh() {
        let ctx = ModelContext(AppContainer.shared)
        let entries: [TranscriptEntry]
        do {
            entries = try ctx.fetch(FetchDescriptor<TranscriptEntry>())
            errorMessage = nil
        } catch {
            logger.error("Failed to load statistics: \(error.localizedDescription)")
            errorMessage = String(
                localized: "Не удалось загрузить статистику. Попробуйте ещё раз.",
                locale: LocalizationManager.shared.locale)
            return
        }

        let calendar = Calendar.current
        let todayEntries = entries.filter { calendar.isDateInToday($0.createdAt) }

        wordsToday = todayEntries.reduce(0) { $0 + $1.wordCount }
        requestsToday = todayEntries.count
        totalWords = entries.reduce(0) { $0 + $1.wordCount }
        totalCharacters = entries.reduce(0) { $0 + $1.characterCount }
        totalRequests = entries.count
        totalRecordingSeconds = entries.reduce(0) { $0 + $1.durationSeconds }

        var counts: [String: Int] = [:]
        for entry in entries {
            guard let app = entry.targetApp, !app.isEmpty else { continue }
            counts[app, default: 0] += 1
        }
        topApps =
            counts
            .sorted { $0.value > $1.value }
            .prefix(5)
            .map { TopApp(name: $0.key, count: $0.value) }
    }
}
