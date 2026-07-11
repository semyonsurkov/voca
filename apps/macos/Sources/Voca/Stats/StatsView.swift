import SwiftUI

/// Usage statistics — stat card grid + top target apps.
struct StatsView: View {
    @State private var stats = StatsModel.shared

    private let columns = [
        GridItem(.adaptive(minimum: 180), spacing: VocaTheme.space3)
    ]

    var body: some View {
        Group {
            if let message = stats.errorMessage {
                errorState(message)
            } else if stats.hasData {
                content
            } else {
                emptyState
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Статистика")
        .onAppear { stats.refresh() }
    }

    // MARK: - Content

    private var content: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VocaTheme.space6) {
                LazyVGrid(columns: columns, spacing: VocaTheme.space3) {
                    StatCard(icon: "text.word.spacing", value: "\(stats.wordsToday)", title: "Слов сегодня")
                    StatCard(icon: "mic.fill", value: "\(stats.requestsToday)", title: "Диктовок сегодня")
                    StatCard(icon: "sum", value: "\(stats.totalWords)", title: "Всего слов")
                    StatCard(icon: "character.cursor.ibeam", value: "\(stats.totalCharacters)", title: "Всего символов")
                    StatCard(icon: "waveform", value: "\(stats.totalRequests)", title: "Всего диктовок")
                    StatCard(icon: "clock.fill", value: stats.recordingTimeDisplay, title: "Время записи")
                }

                if !stats.topApps.isEmpty {
                    topAppsSection
                }
            }
            .padding(VocaTheme.space6)
            .frame(maxWidth: 920)
            .frame(maxWidth: .infinity)
        }
    }

    private var topAppsSection: some View {
        VStack(alignment: .leading, spacing: VocaTheme.space3) {
            Text("Куда диктуешь чаще всего")
                .font(VocaTheme.fontTitle)
                .foregroundStyle(VocaTheme.textPrimary)

            VStack(spacing: VocaTheme.space2) {
                let maxCount = stats.topApps.first?.count ?? 1
                ForEach(stats.topApps) { app in
                    TopAppRow(app: app, fraction: Double(app.count) / Double(maxCount))
                }
            }
            .padding(VocaTheme.space4)
            .background(cardBackground)
        }
    }

    private var emptyState: some View {
        ContentUnavailableView {
            Label("Пока нет данных", systemImage: "chart.bar")
        } description: {
            Text("Статистика появится после первых диктовок.")
        }
    }

    private func errorState(_ message: String) -> some View {
        ContentUnavailableView {
            Label("Не удалось загрузить данные", systemImage: "exclamationmark.triangle")
        } description: {
            Text(message)
        } actions: {
            Button("Повторить") { stats.refresh() }
                .buttonStyle(.borderedProminent)
        }
    }

    private var cardBackground: some View {
        RoundedRectangle(cornerRadius: VocaTheme.radiusLG)
            .fill(VocaTheme.surface)
            .stroke(VocaTheme.border, lineWidth: 1)
    }
}

// MARK: - Stat card

private struct StatCard: View {
    let icon: String
    let value: String
    let title: String

    var body: some View {
        VStack(alignment: .leading, spacing: VocaTheme.space2) {
            Image(systemName: icon)
                .font(.system(size: 14))
                .foregroundStyle(VocaTheme.accent)
                .frame(width: 28, height: 28)
                .background(VocaTheme.accent.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusSM))

            Text(value)
                .font(VocaTheme.fontDisplay)
                .foregroundStyle(VocaTheme.textPrimary)
                .contentTransition(.numericText())

            Text(title)
                .font(VocaTheme.fontCaption)
                .foregroundStyle(VocaTheme.textSecondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(VocaTheme.space4)
        .background(
            RoundedRectangle(cornerRadius: VocaTheme.radiusLG)
                .fill(VocaTheme.surface)
                .stroke(VocaTheme.border, lineWidth: 1)
        )
        .shadow(color: VocaTheme.cardShadow, radius: 6, y: 2)
    }
}

// MARK: - Top app row

private struct TopAppRow: View {
    let app: StatsModel.TopApp
    let fraction: Double

    var body: some View {
        HStack(spacing: VocaTheme.space3) {
            Text(app.name)
                .font(VocaTheme.fontBodyMedium)
                .foregroundStyle(VocaTheme.textPrimary)
                .lineLimit(1)
                .frame(width: 140, alignment: .leading)

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule()
                        .fill(VocaTheme.textMuted.opacity(0.15))
                    Capsule()
                        .fill(VocaTheme.accentGradient)
                        .frame(width: max(6, geo.size.width * fraction))
                }
            }
            .frame(height: 6)

            Text("\(app.count)")
                .font(VocaTheme.fontMono)
                .foregroundStyle(VocaTheme.textSecondary)
                .frame(width: 32, alignment: .trailing)
        }
    }
}
