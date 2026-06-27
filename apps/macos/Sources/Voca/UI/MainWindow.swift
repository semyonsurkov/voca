import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable {
    case history = "История"
    case stats = "Статистика"
    case settings = "Настройки"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .history: return "clock"
        case .stats: return "chart.bar"
        case .settings: return "gearshape"
        }
    }
}

struct MainWindow: View {
    @State private var selection: SidebarItem? = .history

    var body: some View {
        NavigationSplitView {
            List(SidebarItem.allCases, selection: $selection) { item in
                Label(item.rawValue, systemImage: item.systemImage)
                    .tag(item)
            }
            .navigationTitle("Voca")
            .listStyle(.sidebar)
        } detail: {
            switch selection {
            case .history:
                HistoryPlaceholderView()
            case .stats:
                StatsPlaceholderView()
            case .settings:
                SettingsView()
            case nil:
                Text("Выбери раздел")
                    .foregroundStyle(.secondary)
            }
        }
        .frame(minWidth: 800, minHeight: 500)
    }
}

// MARK: - Settings

struct SettingsView: View {
    @State private var groqKey: String = ""
    @State private var groqKeySaved = false
    @ObservedObject private var prefs = Preferences.shared

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: VocaTheme.space6) {
                apiKeysSection
                Divider()
                dictationSection
                Divider()
                hotkeyHintSection
            }
            .padding(VocaTheme.space6)
            .frame(maxWidth: 600, alignment: .leading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Настройки")
        .onAppear {
            groqKey = ProviderKeys.get(.groq) ?? ""
            groqKeySaved = !groqKey.isEmpty
        }
    }

    // MARK: - Sections

    private var apiKeysSection: some View {
        VStack(alignment: .leading, spacing: VocaTheme.space4) {
            sectionHeader(
                icon: "key.fill",
                title: "API-ключи",
                subtitle: "Ключи хранятся в защищённом Keychain macOS"
            )

            groqKeyRow
        }
    }

    private var groqKeyRow: some View {
        VStack(alignment: .leading, spacing: VocaTheme.space2) {
            HStack {
                Text("Groq")
                    .font(.system(size: 14, weight: .medium))
                if groqKeySaved {
                    Text("• Настроен")
                        .font(.caption)
                        .foregroundStyle(.green)
                }
            }

            HStack(spacing: VocaTheme.space2) {
                SecureField("gsk_…", text: $groqKey)
                    .textFieldStyle(.roundedBorder)
                    .onChange(of: groqKey) { _, _ in groqKeySaved = false }

                Button(groqKeySaved ? "Сохранено ✓" : "Сохранить") {
                    let trimmed = groqKey.trimmingCharacters(in: .whitespaces)
                    ProviderKeys.set(trimmed, for: .groq)
                    groqKeySaved = true
                }
                .disabled(groqKey.trimmingCharacters(in: .whitespaces).isEmpty || groqKeySaved)
                .buttonStyle(.borderedProminent)
                .tint(groqKeySaved ? .green : VocaTheme.accent)
            }

            Link("Получить ключ → console.groq.com",
                 destination: URL(string: "https://console.groq.com/keys")!)
                .font(.caption)
                .foregroundStyle(VocaTheme.accent)
        }
        .padding(VocaTheme.space4)
        .background(
            RoundedRectangle(cornerRadius: VocaTheme.radiusMD)
                .fill(Color.white.opacity(0.04))
                .stroke(Color.white.opacity(0.08), lineWidth: 1)
        )
    }

    private var dictationSection: some View {
        VStack(alignment: .leading, spacing: VocaTheme.space4) {
            sectionHeader(
                icon: "waveform",
                title: "Диктовка",
                subtitle: "Поведение после распознавания"
            )

            Toggle(isOn: $prefs.autoSend) {
                VStack(alignment: .leading, spacing: VocaTheme.space1) {
                    Text("Отправлять Enter после вставки")
                        .font(.system(size: 14))
                    Text("Нажимает Return сразу после вставки текста — удобно для мессенджеров")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
        }
    }

    private var hotkeyHintSection: some View {
        VStack(alignment: .leading, spacing: VocaTheme.space4) {
            sectionHeader(
                icon: "command",
                title: "Хоткей диктовки",
                subtitle: "Push-to-talk — удерживай для записи, отпусти для распознавания"
            )

            HStack(spacing: VocaTheme.space2) {
                hotkeyChip("⌃ Control")
                Text("+")
                    .foregroundStyle(.secondary)
                hotkeyChip("⌥ Option")
                Text("(удержание)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Text("Или используй кнопку записи в попапе меню-бара.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Helpers

    private func sectionHeader(icon: String, title: String, subtitle: String) -> some View {
        VStack(alignment: .leading, spacing: VocaTheme.space1) {
            Label(title, systemImage: icon)
                .font(.system(size: 15, weight: .semibold))
            Text(subtitle)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func hotkeyChip(_ label: String) -> some View {
        Text(label)
            .font(.system(size: 12, weight: .medium, design: .monospaced))
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: VocaTheme.radiusSM)
                    .fill(Color.white.opacity(0.08))
                    .stroke(Color.white.opacity(0.15), lineWidth: 1)
            )
    }
}

// MARK: - Placeholder screens (filled in Phase 3)

struct HistoryPlaceholderView: View {
    var body: some View {
        VStack(spacing: VocaTheme.space4) {
            Image(systemName: "clock")
                .font(.system(size: 48))
                .foregroundStyle(VocaTheme.textMuted)
            Text("История диктовок")
                .font(.title2)
                .fontWeight(.semibold)
            Text("Здесь появятся твои записи")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("История")
    }
}

struct StatsPlaceholderView: View {
    var body: some View {
        VStack(spacing: VocaTheme.space4) {
            Image(systemName: "chart.bar")
                .font(.system(size: 48))
                .foregroundStyle(VocaTheme.textMuted)
            Text("Статистика")
                .font(.title2)
                .fontWeight(.semibold)
            Text("Данные появятся после первых диктовок")
                .foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .navigationTitle("Статистика")
    }
}
