import SwiftUI

enum SidebarItem: String, CaseIterable, Identifiable {
    case history = "История"
    case stats = "Статистика"
    case settings = "Настройки"

    var id: String { rawValue }

    var systemImage: String {
        switch self {
        case .history: return "clock.arrow.circlepath"
        case .stats: return "chart.bar.xaxis"
        case .settings: return "gearshape"
        }
    }
}

struct MainWindow: View {
    @AppStorage("recording_hotkey") private var recordingHotkey = Preferences.defaultRecordingHotkey
    @State private var selection: SidebarItem? = .history
    @State private var isSidebarVisible = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        HStack(spacing: 0) {
            if isSidebarVisible {
                sidebar
                    .transition(reduceMotion ? .opacity : .move(edge: .leading).combined(with: .opacity))
            }
            detail
        }
        // Sidebar toggle lives in the window toolbar next to the traffic
        // lights — the standard macOS placement (Finder, Notes, Safari)
        .toolbar {
            ToolbarItem(placement: .navigation) {
                Button {
                    withAnimation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionStandard)) {
                        isSidebarVisible.toggle()
                    }
                } label: {
                    Image(systemName: "sidebar.leading")
                }
                .help(isSidebarVisible ? "Скрыть боковую панель" : "Показать боковую панель")
                .accessibilityLabel(isSidebarVisible ? "Скрыть боковую панель" : "Показать боковую панель")
            }
        }
        .tint(VocaTheme.accent)
        .frame(minWidth: 840, minHeight: 560)
        .onReceive(NotificationCenter.default.publisher(for: .vocaOpenMainWindow)) { note in
            guard let screen = note.userInfo?["screen"] as? String else { return }
            switch screen {
            case "history": selection = .history
            case "stats": selection = .stats
            case "settings": selection = .settings
            default: break
            }
        }
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            sidebarBrand

            VStack(spacing: VocaTheme.space1) {
                ForEach(SidebarItem.allCases) { item in
                    MainSidebarRow(
                        item: item,
                        isSelected: selection == item,
                        onSelect: { selection = item }
                    )
                }
            }
            .padding(.horizontal, VocaTheme.space2)

            Spacer(minLength: VocaTheme.space4)

            hotkeyHint
        }
        .frame(width: 208)
        .background(VocaTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusLG, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: VocaTheme.radiusLG, style: .continuous)
                .stroke(VocaTheme.borderStrong, lineWidth: 1)
        }
        .padding(VocaTheme.space2)
    }

    @ViewBuilder
    private var detail: some View {
        Group {
            switch selection {
            case .history:
                HistoryView()
            case .stats:
                StatsView()
            case .settings:
                SettingsView()
            case nil:
                ContentUnavailableView("Выберите раздел", systemImage: "sidebar.left")
            }
        }
        .id(selection)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VocaTheme.surface)
        .clipShape(RoundedRectangle(cornerRadius: VocaTheme.radiusLG, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: VocaTheme.radiusLG, style: .continuous)
                .stroke(VocaTheme.borderStrong, lineWidth: 1)
        }
        .padding(VocaTheme.space2)
    }

    private var sidebarBrand: some View {
        HStack(spacing: VocaTheme.space3) {
            VocaLogo(size: 34)
            VStack(alignment: .leading, spacing: 1) {
                Text("Voca")
                    .font(VocaTheme.fontTitle)
                Text("Голосовой ввод")
                    .font(VocaTheme.fontCaption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, VocaTheme.space3)
        .padding(.top, VocaTheme.space2)
        .padding(.bottom, VocaTheme.space4)
    }

    private var hotkeyHint: some View {
        HStack(spacing: VocaTheme.space2) {
            Image(systemName: "mic.fill")
                .font(VocaTheme.fontCaption)
                .foregroundStyle(VocaTheme.accent)
            Text("Удерживайте")
                .foregroundStyle(.secondary)
            Spacer(minLength: 4)
            Text(GlobalHotkey.HotkeyConfig.label(forJSON: recordingHotkey))
                .font(VocaTheme.fontCaptionMedium)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
        }
        .font(VocaTheme.fontCaption)
        .padding(VocaTheme.space3)
        .background(.bar)
        .overlay(alignment: .top) { Divider() }
    }
}

private struct MainSidebarRow: View {
    let item: SidebarItem
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onSelect) {
            Label(item.rawValue, systemImage: item.systemImage)
                .symbolRenderingMode(.monochrome)
                .font(VocaTheme.fontBodyMedium)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, VocaTheme.space3)
                .frame(height: 40)
                .contentShape(Rectangle())
                .background {
                    if isSelected {
                        RoundedRectangle(cornerRadius: VocaTheme.radiusMD, style: .continuous)
                            .fill(VocaTheme.accentGradient)
                    } else if isHovered {
                        RoundedRectangle(cornerRadius: VocaTheme.radiusMD, style: .continuous)
                            .fill(VocaTheme.surfaceElevated)
                    }
                }
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? VocaTheme.textOnAccent : VocaTheme.textPrimary)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: isHovered)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

