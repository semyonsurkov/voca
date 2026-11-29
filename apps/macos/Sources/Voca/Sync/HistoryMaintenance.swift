import Foundation
import SwiftData
import os

/// Срок хранения истории диктовки. Значение хранится числом дней, ноль
/// означает бессрочное хранение и требует отдельного подтверждения в настройках.
enum HistoryRetention: Int, CaseIterable, Identifiable {
    case week = 7
    case month = 30
    case quarter = 90
    case year = 365
    case forever = 0

    static let `default` = HistoryRetention.quarter

    var id: Int { rawValue }

    var displayName: String {
        switch self {
        case .week: return "7 дней"
        case .month: return "30 дней"
        case .quarter: return "90 дней"
        case .year: return "Год"
        case .forever: return "Бессрочно"
        }
    }
}

/// Удаление устаревших записей истории.
///
/// Контекст передаётся снаружи, а не создаётся здесь: список в окне истории
/// построен на `@Query` от контекста представления, и удаление, сохранённое в
/// стороннем `ModelContext`, до него не доходит. Окно оставалось бы
/// заполненным ссылками на удалённые записи.
enum HistoryMaintenance {
    private static let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "Storage")

    /// Первый запуск версии со сроком хранения не должен стирать то, что
    /// человек накопил до её появления. Если история уже есть, а срок ни разу
    /// не выбирали, включается бессрочное хранение: настройки покажут
    /// предупреждение, и выбор останется за человеком.
    @MainActor
    static func applyRetentionDefaultOnFirstRun(_ prefs: Preferences, in context: ModelContext) {
        guard !prefs.hasChosenHistoryRetention else { return }
        let existing = (try? context.fetchCount(FetchDescriptor<TranscriptEntry>())) ?? 0
        prefs.historyRetention = existing > 0 ? .forever : .default
        logger.notice("History retention initialised for \(existing) existing entries")
    }

    /// Вызывается при запуске до того, как окно истории покажет записи:
    /// человек не должен увидеть то, что по сроку хранения уже удалено.
    @discardableResult
    static func purgeExpiredEntries(retention: HistoryRetention, in context: ModelContext) -> Int {
        guard let descriptor = expiredDescriptor(retention: retention) else { return 0 }
        do {
            let expired = try context.fetch(descriptor)
            guard !expired.isEmpty else { return 0 }
            for entry in expired { context.delete(entry) }
            try context.save()
            AppContainer.restrictStoreFiles()
            logger.info("History retention: removed \(expired.count) entries older than \(retention.rawValue) days")
            return expired.count
        } catch {
            logger.error("History retention failed: \(error.localizedDescription)")
            return 0
        }
    }

    /// Сколько записей попадёт под удаление при выбранном сроке. Нужно, чтобы
    /// спросить подтверждение числом, а не общими словами.
    static func expiredCount(retention: HistoryRetention, in context: ModelContext) -> Int {
        guard let descriptor = expiredDescriptor(retention: retention) else { return 0 }
        return (try? context.fetchCount(descriptor)) ?? 0
    }

    private static func expiredDescriptor(retention: HistoryRetention) -> FetchDescriptor<TranscriptEntry>? {
        guard retention != .forever else { return nil }
        guard
            let cutoff = Calendar.current.date(
                byAdding: .day,
                value: -retention.rawValue,
                to: Date()
            )
        else { return nil }
        return FetchDescriptor<TranscriptEntry>(predicate: #Predicate { $0.createdAt < cutoff })
    }

    /// Полная очистка по требованию пользователя.
    @discardableResult
    static func deleteAllEntries(in context: ModelContext) -> Int {
        do {
            let all = try context.fetch(FetchDescriptor<TranscriptEntry>())
            for entry in all { context.delete(entry) }
            try context.save()
            AppContainer.restrictStoreFiles()
            logger.info("History cleared: \(all.count) entries removed")
            return all.count
        } catch {
            logger.error("History clear failed: \(error.localizedDescription)")
            return 0
        }
    }

    /// Выгрузка истории в JSON. Файл пишется туда, куда указал пользователь,
    /// и никуда не отправляется.
    static func exportJSON(from context: ModelContext) throws -> Data {
        var descriptor = FetchDescriptor<TranscriptEntry>()
        descriptor.sortBy = [SortDescriptor(\.createdAt, order: .reverse)]
        let entries = try context.fetch(descriptor)

        let payload = entries.map { entry in
            ExportedEntry(
                id: entry.id,
                createdAt: entry.createdAt,
                transcript: entry.transcript,
                wordCount: entry.wordCount,
                characterCount: entry.characterCount,
                durationSeconds: entry.durationSeconds,
                transcriptionMode: entry.transcriptionMode,
                recognitionLanguage: entry.recognitionLanguage,
                targetApp: entry.targetApp
            )
        }

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .iso8601
        return try encoder.encode(payload)
    }

    private struct ExportedEntry: Encodable {
        let id: String
        let createdAt: Date
        let transcript: String
        let wordCount: Int
        let characterCount: Int
        let durationSeconds: Double
        let transcriptionMode: String
        let recognitionLanguage: String
        let targetApp: String?
    }
}
