import SwiftUI
import SwiftData
import AppKit
import UniformTypeIdentifiers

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
    @State private var showClearAllConfirm = false
    @State private var exportError: String?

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
            controls
            Divider()
            if let quarantined = AppContainer.quarantinedStorePath {
                quarantineNotice(path: quarantined)
                Divider()
            }
            Group {
                if filtered.isEmpty {
                    emptyState
                } else {
                    entryList
                }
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
        .alert("Удалить всю историю?", isPresented: $showClearAllConfirm) {
            Button("Удалить всё", role: .destructive) {
                HistoryMaintenance.deleteAllEntries(in: modelContext)
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            Text("Все \(entries.count) записей будут удалены с диска навсегда. Отменить это нельзя.")
        }
        .alert("Не удалось выгрузить историю", isPresented: Binding(
            get: { exportError != nil },
            set: { if !$0 { exportError = nil } }
        )) {
            Button("Понятно", role: .cancel) { exportError = nil }
        } message: {
            Text(exportError ?? "")
        }
    }

    private var controls: some View {
        HStack(spacing: VocaTheme.space3) {
            HStack(spacing: VocaTheme.space2) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField("Поиск в истории", text: $search)
                    .textFieldStyle(.plain)
                if !search.isEmpty {
                    Button { search = "" } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .help("Очистить поиск")
                    .accessibilityLabel("Очистить поиск")
                }
            }
            .padding(.horizontal, VocaTheme.space3)
            .frame(width: 240, height: 30)
            .background(VocaTheme.surface, in: RoundedRectangle(cornerRadius: VocaTheme.radiusMD))
            .overlay {
                RoundedRectangle(cornerRadius: VocaTheme.radiusMD)
                    .stroke(VocaTheme.border, lineWidth: 1)
            }

            Spacer(minLength: VocaTheme.space3)

            Picker("Период", selection: $filter) {
                ForEach(TimeFilter.allCases, id: \.self) { item in
                    Text(item.rawValue).tag(item)
                }
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            // Native control — keep the user's system accent, not the brand
            // tint inherited from MainWindow
            .tint(VocaTheme.systemAccent)
            .frame(width: 320)

            Menu {
                Button("Выгрузить историю в файл…") { exportHistory() }
                    .disabled(entries.isEmpty)
                Divider()
                Button("Удалить всю историю…", role: .destructive) { showClearAllConfirm = true }
                    .disabled(entries.isEmpty)
            } label: {
                Image(systemName: "ellipsis.circle")
            }
            .menuStyle(.borderlessButton)
            .fixedSize()
            .help("Выгрузка и удаление истории")
            .accessibilityLabel("Действия с историей")
        }
        .padding(.horizontal, VocaTheme.space4)
        .padding(.vertical, VocaTheme.space3)
        .background(.bar)
    }

    /// Пустая история после карантина базы выглядит как потеря данных, хотя
    /// файл лежит рядом. Молчать об этом нельзя.
    private func quarantineNotice(path: String) -> some View {
        HStack(spacing: VocaTheme.space2) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(VocaTheme.warning)
            VStack(alignment: .leading, spacing: 2) {
                Text("Прежняя история не открылась и отложена в сторону")
                    .font(VocaTheme.fontBodyMedium)
                Text("Файл сохранён рядом с базой, данные не удалены.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Показать в Finder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
            }
        }
        .padding(.horizontal, VocaTheme.space4)
        .padding(.vertical, VocaTheme.space3)
        .background(VocaTheme.warning.opacity(0.08))
    }

    // MARK: - Export

    /// Файл пишется туда, куда указал человек, и никуда не отправляется.
    private func exportHistory() {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.json]
        panel.nameFieldStringValue = "voca-history-\(Self.exportDateFormatter.string(from: Date())).json"
        panel.title = "Выгрузить историю"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let data = try HistoryMaintenance.exportJSON(from: modelContext)
            try data.write(to: url, options: .atomic)
        } catch {
            exportError = error.localizedDescription
        }
    }

    private static let exportDateFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter
    }()

    // MARK: - List

    private var entryList: some View {
        ScrollView {
            LazyVStack(spacing: VocaTheme.space2) {
                ForEach(filtered) { entry in
                    HistoryCard(entry: entry) { toDelete = entry }
                        .transition(.opacity)
                }
            }
            .padding(.horizontal, VocaTheme.space4)
            .padding(.vertical, VocaTheme.space4)
            .frame(maxWidth: 920)
            .frame(maxWidth: .infinity)
        }
    }

    // MARK: - Empty state

    private var emptyState: some View {
        ContentUnavailableView {
            Label(search.isEmpty ? "История пуста" : "Ничего не найдено",
                  systemImage: search.isEmpty ? "clock" : "magnifyingglass")
        } description: {
            Text(search.isEmpty
                 ? "Начните диктовку — распознанный текст появится здесь."
                 : "Измените запрос или выберите другой период.")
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
    @State private var hovered = false
    @State private var copyHovered = false
    @State private var deleteHovered = false
    @State private var expandHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Обрезан ли текст на самом деле.
    ///
    /// Раньше здесь стояла оценка по числу символов, и на широком окне кнопка
    /// появлялась над текстом, который целиком помещался: нажатие не меняло
    /// ничего. Теперь сравниваются фактические высоты обрезанного и полного
    /// текста.
    @State private var isTruncated = false

    private var needsExpand: Bool { isTruncated }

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
        .background(
            RoundedRectangle(cornerRadius: VocaTheme.radiusLG)
                .fill(hovered ? VocaTheme.surfaceElevated : VocaTheme.surface)
                .stroke(VocaTheme.border, lineWidth: 1)
        )
        .shadow(color: hovered ? VocaTheme.cardShadow : .clear, radius: 8, y: 3)
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: hovered)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top, spacing: VocaTheme.space2) {
            VStack(alignment: .leading, spacing: VocaTheme.space1) {
                Text(relativeTime(entry.createdAt))
                    .font(VocaTheme.fontCaption)
                    .foregroundStyle(VocaTheme.textMuted)
                HStack(spacing: VocaTheme.space1) {
                    if let app = entry.targetApp, !app.isEmpty {
                        chip(app, color: VocaTheme.accentWarm)
                    }
                    chip(
                        entry.transcriptionMode == "offline" ? "Offline" : "Groq",
                        color: entry.transcriptionMode == "offline" ? VocaTheme.warning : VocaTheme.accent
                    )
                }
            }
            Spacer()
            HStack(spacing: VocaTheme.space2) {
                copyButton
                deleteButton
            }
            // Actions surface on hover — the card stays calm otherwise
            // (copied-state stays visible so the checkmark doesn't vanish)
            .opacity(hovered || copied ? 1 : 0.55)
            .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: hovered)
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
                .frame(width: 26, height: 26)
                .background(.quaternary.opacity(copyHovered ? 1 : 0), in: RoundedRectangle(cornerRadius: 6))
                .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: copied)
        }
        .buttonStyle(.plain)
        .onHover { copyHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: copyHovered)
        .help("Копировать")
        .accessibilityLabel(copied ? "Скопировано" : "Копировать текст")
    }

    private var deleteButton: some View {
        Button(action: onDelete) {
            Image(systemName: "trash")
                .font(.system(size: 12))
                .foregroundStyle(.secondary)
                .frame(width: 26, height: 26)
                .background(.quaternary.opacity(deleteHovered ? 1 : 0), in: RoundedRectangle(cornerRadius: 6))
        }
        .buttonStyle(.plain)
        .onHover { deleteHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: deleteHovered)
        .help("Удалить")
        .accessibilityLabel("Удалить запись")
    }

    // MARK: - Text

    private var transcriptText: some View {
        Text(entry.transcript)
            .font(VocaTheme.fontBody)
            .foregroundStyle(VocaTheme.textPrimary)
            .lineLimit(expanded ? nil : 3)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(truncationProbe)
            .onPreferenceChange(TruncationKey.self) { isTruncated = $0 }
            .onTapGesture {
                guard needsExpand else { return }
                withAnimation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick)) { expanded.toggle() }
            }
    }

    /// Невидимая копия текста без ограничения строк: если она выше
    /// показанной, значит показанная обрезана.
    private var truncationProbe: some View {
        GeometryReader { shown in
            Text(entry.transcript)
                .font(VocaTheme.fontBody)
                .fixedSize(horizontal: false, vertical: true)
                .background(
                    GeometryReader { full in
                        Color.clear.preference(
                            key: TruncationKey.self,
                            value: full.size.height > shown.size.height + 1
                        )
                    }
                )
                .hidden()
        }
    }

    private var expandToggle: some View {
        Button {
            withAnimation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick)) { expanded.toggle() }
        } label: {
            HStack(spacing: VocaTheme.space1) {
                Text(expanded ? "Свернуть" : "Показать полностью")
                    .font(VocaTheme.fontCaptionMedium)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .rotationEffect(.degrees(expanded ? 180 : 0))
            }
            .foregroundStyle(expandHovered ? VocaTheme.accent : VocaTheme.textSecondary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { expandHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: expandHovered)
        .help(expanded ? "Свернуть текст" : "Показать текст полностью")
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
        HStack(spacing: VocaTheme.space1) {
            Image(systemName: icon).font(.system(size: 12))
            Text(text).font(VocaTheme.fontCaption)
        }
        .foregroundStyle(VocaTheme.textMuted)
    }

    // MARK: - Helpers

    private func chip(_ label: String, color: Color) -> some View {
        Text(label)
            .font(VocaTheme.fontMicro)
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.15))
            .foregroundStyle(color)
            .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusSM - 2))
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

private struct TruncationKey: PreferenceKey {
    static let defaultValue = false
    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}
