import SwiftUI
import SwiftData
import AppKit

// MARK: - Filter

private enum TimeFilter: String, CaseIterable {
    case all = "Все"
    case today = "Сегодня"
    case week = "Неделя"
    case month = "Месяц"

    func cutoff(now: Date = Date()) -> Date? {
        let cal = Calendar.current
        switch self {
        case .all:   return nil
        case .today: return cal.startOfDay(for: now)
        case .week:  return cal.date(byAdding: .day, value: -7, to: now)
        case .month: return cal.date(byAdding: .month, value: -1, to: now)
        }
    }
}

// MARK: - HistoryView

@MainActor
struct HistoryView: View {
    @Query(sort: \TranscriptEntry.createdAt, order: .reverse) private var entries: [TranscriptEntry]
    @Environment(\.modelContext) private var modelContext

    @State private var search = ""
    @State private var filter: TimeFilter = .all
    @State private var toDelete: TranscriptEntry?

    private var filtered: [TranscriptEntry] {
        let cutoff = filter.cutoff()
        return entries.filter { entry in
            let inTime = cutoff.map { entry.createdAt >= $0 } ?? true
            guard inTime else { return false }
            if search.isEmpty { return true }
            return entry.transcript.localizedCaseInsensitiveContains(search)
                || (entry.targetApp?.localizedCaseInsensitiveContains(search) ?? false)
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbarRow
            Divider()
            if filtered.isEmpty {
                emptyState
            } else {
                entryList
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("История")
        .alert("Удалить запись?", isPresented: Binding(
            get: { toDelete != nil },
            set: { if !$0 { toDelete = nil } }
        )) {
            Button("Удалить", role: .destructive) {
                if let entry = toDelete {
                    modelContext.delete(entry)
                    toDelete = nil
                }
            }
            Button("Отмена", role: .cancel) { toDelete = nil }
        } message: {
            Text("Запись будет удалена навсегда.")
        }
    }

    // MARK: - Toolbar

    private var toolbarRow: some View {
        HStack(spacing: VocaTheme.space2) {
            searchField
            filterPicker
        }
        .padding(.horizontal, VocaTheme.space4)
        .padding(.vertical, VocaTheme.space2 + 2)
    }

    private var searchField: some View {
        HStack(spacing: VocaTheme.space2) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
            TextField("Поиск…", text: $search)
                .textFieldStyle(.plain)
                .font(.system(size: 13))
            if !search.isEmpty {
                Button { search = "" } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, VocaTheme.space2)
        .padding(.vertical, VocaTheme.space1 + 2)
        .background(VocaTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusMD))
    }

    private var filterPicker: some View {
        Picker("", selection: $filter) {
            ForEach(TimeFilter.allCases, id: \.self) { f in
                Text(f.rawValue).tag(f)
            }
        }
        .pickerStyle(.segmented)
        .frame(width: 248)
    }

    // MARK: - List

    private var entryList: some View {
        ScrollView {
            LazyVStack(spacing: VocaTheme.space2) {
                ForEach(filtered) { entry in
                    HistoryCard(entry: entry) { toDelete = entry }
                }
            }
            .padding(.horizontal, VocaTheme.space4)
            .padding(.vertical, VocaTheme.space4)
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        VStack(spacing: VocaTheme.space4) {
            Image(systemName: search.isEmpty ? "clock" : "magnifyingglass")
                .font(.system(size: 48))
                .foregroundStyle(VocaTheme.textMuted)
            Text(search.isEmpty ? "История пуста" : "Ничего не найдено")
                .font(.title2)
                .fontWeight(.semibold)
            Text(search.isEmpty
                 ? "Начни диктовать — записи появятся здесь"
                 : "Попробуй другой запрос")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - HistoryCard

@MainActor
private struct HistoryCard: View {
    let entry: TranscriptEntry
    let onDelete: () -> Void

    @State private var expanded = false
    @State private var copied = false

    private var needsExpand: Bool {
        entry.characterCount > 220 || entry.transcript.contains("\n")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: VocaTheme.space2) {
            header
            transcriptText
            if needsExpand {
                expandToggle
            }
            statsRow
        }
        .padding(VocaTheme.space4)
        .background(VocaTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusLG))
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: VocaTheme.space2) {
            VStack(alignment: .leading, spacing: VocaTheme.space1) {
                Text(relativeTime(entry.createdAt))
                    .font(.system(size: 11))
                    .foregroundStyle(VocaTheme.textMuted)
                HStack(spacing: VocaTheme.space1) {
                    if let app = entry.targetApp, !app.isEmpty {
                        chip(app, color: .blue)
                    }
                    chip(
                        entry.transcriptionMode == "offline" ? "Offline" : "Groq",
                        color: entry.transcriptionMode == "offline" ? .orange : VocaTheme.accent
                    )
                }
            }
            Spacer()
            HStack(spacing: VocaTheme.space2) {
                copyButton
                deleteButton
            }
        }
    }

    private var copyButton: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(entry.transcript, forType: .string)
            copied = true
            Task {
                try? await Task.sleep(nanoseconds: 1_500_000_000)
                copied = false
            }
        } label: {
            Image(systemName: copied ? "checkmark" : "doc.on.doc")
                .font(.system(size: 12))
                .foregroundStyle(copied ? VocaTheme.success : .secondary)
                .animation(.easeOut(duration: 0.15), value: copied)
        }
        .buttonStyle(.plain)
        .help("Копировать")
    }

    private var deleteButton: some View {
        Button(action: onDelete) {
            Image(systemName: "trash")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
        }
        .buttonStyle(.plain)
        .help("Удалить")
    }

    // MARK: - Text

    private var transcriptText: some View {
        Text(entry.transcript)
            .font(.system(size: 13))
            .foregroundStyle(VocaTheme.textPrimary)
            .lineLimit(expanded ? nil : 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .onTapGesture {
                guard needsExpand else { return }
                withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
            }
    }

    private var expandToggle: some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { expanded.toggle() }
        } label: {
            Text(expanded ? "Свернуть" : "Показать полностью")
                .font(.system(size: 11))
                .foregroundStyle(VocaTheme.accent)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Stats

    private var statsRow: some View {
        HStack(spacing: VocaTheme.space4) {
            stat("doc.text", "\(entry.wordCount) сл.")
            stat("character", "\(entry.characterCount) симв.")
            stat("clock", durationString(entry.durationSeconds))
        }
    }

    private func stat(_ icon: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10))
            Text(text).font(.system(size: 11))
        }
        .foregroundStyle(VocaTheme.textMuted)
    }

    // MARK: - Helpers

    private func chip(_ label: String, color: Color) -> some View {
        Text(label)
            .font(.system(size: 10, weight: .medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(RoundedRectangle(cornerRadius: 4))
    }

    private func durationString(_ seconds: Double) -> String {
        let s = Int(seconds)
        return s < 60 ? "\(s)с" : "\(s / 60):\(String(format: "%02d", s % 60))"
    }

    private func relativeTime(_ date: Date) -> String {
        let diff = Date().timeIntervalSince(date)
        if diff < 60 { return "только что" }
        if diff < 3600 { return "\(Int(diff / 60)) мин назад" }
        let cal = Calendar.current
        if cal.isDateInToday(date) { return "Сегодня " + HistoryView.timeFmt.string(from: date) }
        if cal.isDateInYesterday(date) { return "Вчера " + HistoryView.timeFmt.string(from: date) }
        return HistoryView.dateFmt.string(from: date)
    }
}

// MARK: - Formatters (static, allocated once)

private extension HistoryView {
    static let timeFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "HH:mm"; return f
    }()
    static let dateFmt: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "d MMM"; f.locale = Locale(identifier: "ru_RU"); return f
    }()
}
