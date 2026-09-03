import SwiftUI
import SwiftData

private enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "Основные"
    case dictation = "Диктовка"
    #if !OFFLINE_ONLY
    case providers = "Провайдеры"
    #endif
    case appearance = "Оформление"

    var id: Self { self }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .dictation: return "waveform"
        #if !OFFLINE_ONLY
        case .providers: return "key"
        #endif
        case .appearance: return "circle.lefthalf.filled"
        }
    }
}

struct SettingsView: View {
    @State private var page: SettingsPage = .general
    #if !OFFLINE_ONLY
    @State private var groqKey = ""
    @State private var savedKey = ""
    @State private var keyError: String?
    #endif
    @State private var launchAtLoginError: String?
    @State private var pendingRetention: HistoryRetention?
    @State private var pendingRetentionCount = 0
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var l10n = LocalizationManager.shared
    @AppStorage("theme") private var theme: AppTheme = .auto
    @AppStorage("recognition_language") private var recognitionLanguage: RecognitionLanguage = .auto
    @AppStorage("dictation_sound_effects") private var soundEffects = true
    @AppStorage("offline_mode") private var offlineMode = false
    @ObservedObject private var localParakeet = LocalParakeetTranscriber.shared
    @ObservedObject private var streaming = StreamingTranscriber.shared
    @State private var showDeleteModelConfirm = false
    /// Measured once off the main actor — walking the model directory on every
    /// body evaluation would stall the settings window.
    @State private var modelSizeText: String?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    #if !OFFLINE_ONLY
    private var keyIsSaved: Bool { !groqKey.isEmpty && groqKey == savedKey }
    #endif

    private var usesLocalModel: Bool { prefs.usesLocalModel }

    // No inner sidebar — the main window already has one; sections live in
    // a horizontal tab row that works both embedded and in the ⌘, window.
    var body: some View {
        VStack(spacing: 0) {
            pageTabs
            Divider()
            detail
                .id(page)
                .transition(reduceMotion ? .opacity : .opacity.combined(with: .offset(y: 5)))
                .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: page)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(VocaTheme.contentBackground)
        .alert("Удалить записи старше срока?", isPresented: Binding(
            get: { pendingRetention != nil },
            set: { if !$0 { pendingRetention = nil } }
        )) {
            Button("Удалить", role: .destructive) {
                guard let retention = pendingRetention else { return }
                prefs.historyRetention = retention
                HistoryMaintenance.purgeExpiredEntries(
                    retention: retention,
                    in: AppContainer.shared.mainContext
                )
                pendingRetention = nil
            }
            Button("Отмена", role: .cancel) { pendingRetention = nil }
        } message: {
            Text("Записей старше нового срока: \(pendingRetentionCount). Они будут удалены с диска навсегда.")
        }
        .navigationTitle("Настройки")
        .onAppear {
            #if !OFFLINE_ONLY
            savedKey = ProviderKeys.get(.groq) ?? ""
            groqKey = savedKey
            #endif
            // System state is the source of truth — the cached AppStorage
            // bool can drift (e.g. user removed Voca from Login Items by hand).
            prefs.launchAtLogin = LaunchAtLogin.isEnabled
            refreshModelSize()
        }
    }

    private var pageTabs: some View {
        HStack(spacing: VocaTheme.space1) {
            ForEach(SettingsPage.allCases) { item in
                SettingsTab(
                    item: item,
                    isSelected: page == item,
                    onSelect: { page = item }
                )
            }
        }
        .padding(.horizontal, VocaTheme.space3)
        .padding(.vertical, VocaTheme.space2)
        .frame(maxWidth: .infinity)
        .background(.bar)
    }

    @ViewBuilder
    private var detail: some View {
        switch page {
        case .general:
            pageContainer(title: "Основные", subtitle: "Поведение приложения и горячая клавиша") {
                settingsGroup(title: "Язык и поведение") {
                    settingRow("Язык интерфейса", "Меняется мгновенно, без перезапуска") {
                        Picker("", selection: Binding(
                            get: { l10n.language },
                            set: { l10n.setLanguage($0) }
                        )) {
                            ForEach(AppLanguage.allCases, id: \.self) { item in
                                Text(item.displayName).tag(item)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    rowDivider
                    settingRow("Отправлять Enter", "После вставки текста в активное приложение") {
                        Toggle("", isOn: $prefs.autoSend).labelsHidden().toggleStyle(.switch)
                    }
                    rowDivider
                    settingRow("Звуки диктовки", "Сигналы начала и окончания записи") {
                        Toggle("", isOn: $soundEffects).labelsHidden().toggleStyle(.switch)
                    }
                    rowDivider
                    settingRow("Пауза музыки", "Возобновлять воспроизведение после записи") {
                        Toggle("", isOn: $prefs.pauseMediaWhileDictating).labelsHidden().toggleStyle(.switch)
                    }
                }

                settingsGroup(title: "История") {
                    settingRow(
                        "Срок хранения",
                        "Записи старше срока удаляются при запуске приложения"
                    ) {
                        Picker("", selection: retentionBinding) {
                            ForEach(HistoryRetention.allCases) { item in
                                Text(LocalizedStringKey(item.displayName)).tag(item)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                    if prefs.historyRetention == .forever {
                        rowDivider
                        Label(
                            "Расшифровки останутся на диске до тех пор, пока вы не удалите их вручную в окне истории.",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(VocaTheme.warning)
                        .padding(14)
                    }
                    rowDivider
                    Text("История лежит в ~/Library/Application Support/com.semyonsurkov.voca и доступна только вашей учётной записи.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(14)
                }

                settingsGroup(title: "Запуск и Dock") {
                    settingRow("Запуск при входе", "Открывать Voca автоматически при входе в систему") {
                        Toggle("", isOn: launchAtLoginBinding).labelsHidden().toggleStyle(.switch)
                    }
                    rowDivider
                    settingRow("Показывать в Dock", "Иконка приложения в Dock и переключателе задач") {
                        Toggle("", isOn: showInDockBinding).labelsHidden().toggleStyle(.switch)
                    }
                    if let launchAtLoginError {
                        rowDivider
                        Label(launchAtLoginError, systemImage: "exclamationmark.circle.fill")
                            .font(.caption)
                            .foregroundStyle(VocaTheme.error)
                            .padding(14)
                    }
                }

                settingsGroup(title: "Горячая клавиша") {
                    HotkeyRecorder(binding: .dictation)
                        .padding(14)
                    rowDivider
                    Text("Esc отменяет текущую запись. Клик по плавающей панели запускает и останавливает диктовку.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(14)
                }

                settingsGroup(title: "Хоткей истории") {
                    HotkeyRecorder(binding: .history)
                        .padding(14)
                    rowDivider
                    Text("Комбинация с модификатором (по умолчанию ⌃H) открывает и закрывает окно истории.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(14)
                }
            }

        case .dictation:
            pageContainer(title: "Диктовка", subtitle: "Язык и параметры распознавания") {
                settingsGroup {
                    settingRow(
                        "Язык распознавания",
                        usesLocalModel
                            ? "Локальная модель определяет язык сама, включая смешанную речь"
                            : "Автоматическое определение подходит для нескольких языков"
                    ) {
                        Picker("", selection: $recognitionLanguage) {
                            ForEach(RecognitionLanguage.allCases, id: \.self) { language in
                                Text(LocalizedStringKey(language.displayName)).tag(language)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                        .disabled(usesLocalModel)
                    }
                }

                settingsGroup(title: "Режим распознавания") {
                    #if !OFFLINE_ONLY
                    HStack(spacing: 8) {
                        modeSegment("Online", isSelected: !offlineMode) { offlineMode = false }
                        modeSegment("Offline", isSelected: offlineMode) {
                            offlineMode = true
                            Task { await LocalParakeetTranscriber.shared.prepare() }
                        }
                    }
                    .padding(14)
                    rowDivider
                    #endif
                    Text(usesLocalModel
                         ? "Parakeet TDT v3 работает полностью на этом Mac через Apple Neural Engine. Аудио и текст не покидают компьютер."
                         : "Groq обеспечивает самое быстрое облачное распознавание. Аудио отправляется провайдеру.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(14)

                    if usesLocalModel {
                        rowDivider
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("Локальная модель").font(.body.weight(.medium))
                                    Text(modelSubtitle)
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text("Рекомендовано")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(VocaTheme.success)
                            }
                            localModelStatus
                            localModelActions
                        }
                        .padding(14)
                        .confirmationDialog(
                            "Удалить локальную модель?",
                            isPresented: $showDeleteModelConfirm,
                            titleVisibility: .visible
                        ) {
                            Button("Удалить", role: .destructive) {
                                Task {
                                    await localParakeet.deleteModel()
                                    refreshModelSize()
                                }
                            }
                            Button("Отмена", role: .cancel) {}
                        } message: {
                            Text("Освободит ~460 МБ. Для офлайн-распознавания модель придётся скачать заново.")
                        }

                        rowDivider
                        settingRow(
                            "Живой ввод (эксперимент)",
                            "Показывать текст в реальном времени по мере речи. Финал уточняется вторым проходом."
                        ) {
                            Toggle("", isOn: liveStreamingBinding).labelsHidden().toggleStyle(.switch)
                        }
                        if prefs.liveStreaming {
                            streamingModelStatus
                                .padding(.horizontal, 14)
                                .padding(.bottom, 14)
                        }
                    }
                }
            }

        #if !OFFLINE_ONLY
        case .providers:
            pageContainer(title: "Провайдеры", subtitle: "Подключение сервисов распознавания") {
                settingsGroup(title: "Groq") {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Label(keyIsSaved ? "Подключён" : "API-ключ", systemImage: keyIsSaved ? "checkmark.circle.fill" : "key")
                                .foregroundStyle(keyIsSaved ? VocaTheme.success : VocaTheme.textPrimary)
                            Spacer()
                            Link("Получить ключ", destination: URL(string: "https://console.groq.com/keys")!)
                        }
                        HStack(spacing: 8) {
                            SecureField("gsk_…", text: $groqKey)
                                .textFieldStyle(.roundedBorder)
                            Button(keyIsSaved ? "Сохранено" : "Сохранить") { saveKey() }
                                .buttonStyle(.borderedProminent)
                                .disabled(groqKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || keyIsSaved)
                        }
                        Text("Ключ хранится локально в защищённом Keychain macOS.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if let keyError {
                            Label(keyError, systemImage: "exclamationmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(VocaTheme.error)
                        }
                    }
                    .padding(14)
                }
            }
        #endif

        case .appearance:
            pageContainer(title: "Оформление", subtitle: "Внешний вид Voca") {
                settingsGroup {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Тема").font(.body.weight(.medium))
                        Picker("Тема", selection: $theme) {
                            ForEach(AppTheme.allCases, id: \.self) { item in
                                Label(LocalizedStringKey(item.displayName), systemImage: themeIcon(item)).tag(item)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                        Text("Автоматическая тема следует настройкам оформления macOS.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding(14)
                }
            }
        }
    }

    private func pageContainer<Content: View>(
        title: String,
        subtitle: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(LocalizedStringKey(title)).font(.title2.weight(.semibold))
                    Text(LocalizedStringKey(subtitle)).font(.subheadline).foregroundStyle(.secondary)
                }
                content()
            }
            .padding(28)
            .frame(maxWidth: 640, alignment: .leading)
            .frame(maxWidth: .infinity, alignment: .top)
        }
    }

    private func settingsGroup<Content: View>(
        title: String? = nil,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let title {
                Text(LocalizedStringKey(title.uppercased()))
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 14)
                    .padding(.top, 12)
                    .padding(.bottom, 6)
            }
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(VocaTheme.surface, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(VocaTheme.border, lineWidth: 1)
        }
    }

    private func settingRow<Control: View>(
        _ title: String,
        _ subtitle: String,
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 16) {
            VStack(alignment: .leading, spacing: 3) {
                Text(LocalizedStringKey(title)).font(.body.weight(.medium))
                Text(LocalizedStringKey(subtitle)).font(.caption).foregroundStyle(.secondary)
            }
            Spacer(minLength: 20)
            control()
        }
        .padding(14)
    }

    private var rowDivider: some View {
        Divider().padding(.leading, 14)
    }

    private var modelSubtitle: String {
        "Parakeet TDT v3 · русский · " + (modelSizeText ?? "≈460 МБ")
    }

    @MainActor
    private func refreshModelSize() {
        let transcriber = localParakeet
        Task {
            let bytes = await Task.detached(priority: .utility) {
                transcriber.installedSizeBytes()
            }.value
            modelSizeText = bytes.map { ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) }
        }
    }

    @ViewBuilder
    private var localModelActions: some View {
        switch localParakeet.state {
        case .notDownloaded:
            Button("Скачать модель") {
                Task { await localParakeet.prepare() }
            }
            .buttonStyle(.borderedProminent)
        case .failed:
            // Через deleteModel, а не напрямую prepare(): после расхождения
            // контрольных сумм повторная загрузка заперта, и снимает запрет
            // только явная просьба человека. Иначе кнопка молча ничего не
            // делает, хотя текст ошибки велит загрузить модель заново.
            Button("Загрузить заново") {
                Task {
                    await localParakeet.deleteModel()
                    await localParakeet.prepare()
                    refreshModelSize()
                }
            }
            .buttonStyle(.borderedProminent)
        case .ready:
            Button("Удалить модель", role: .destructive) {
                showDeleteModelConfirm = true
            }
            .buttonStyle(.bordered)
        case .downloading, .preparing:
            EmptyView()
        }
    }

    private var liveStreamingBinding: Binding<Bool> {
        Binding(
            get: { prefs.liveStreaming },
            set: { newValue in
                prefs.liveStreaming = newValue
                // Явное включение человеком снимает запрет, поставленный
                // расхождением контрольных сумм: иначе переключатель немой.
                if newValue { Task { await StreamingTranscriber.shared.reloadAfterIntegrityFailure() } }
            }
        )
    }

    @ViewBuilder
    private var streamingModelStatus: some View {
        switch streaming.state {
        case .notDownloaded:
            Label("Стриминговая модель не загружена", systemImage: "icloud.and.arrow.down")
                .font(.caption).foregroundStyle(.secondary)
        case .downloading:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Загрузка стриминговой модели…")
            }
            .font(.caption).foregroundStyle(.secondary)
        case .preparing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Подготовка модели…")
            }
            .font(.caption).foregroundStyle(.secondary)
        case .ready:
            Label("Готово к живому вводу", systemImage: "checkmark.circle.fill")
                .font(.caption).foregroundStyle(VocaTheme.success)
        case .failed(let message):
            Label("Ошибка: \(message)", systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(VocaTheme.error)
        }
    }

    @ViewBuilder
    private var localModelStatus: some View {
        switch localParakeet.state {
        case .notDownloaded:
            Label("Модель не загружена", systemImage: "icloud.and.arrow.down")
                .font(.caption).foregroundStyle(.secondary)
        case .downloading(let progress):
            VStack(alignment: .leading, spacing: 5) {
                HStack {
                    Label("Загрузка модели", systemImage: "arrow.down.circle")
                    Spacer()
                    Text("\(Int(progress * 100))%")
                }
                ProgressView(value: progress)
            }
            .font(.caption)
        case .preparing:
            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Модель загружена, подготавливаю Core ML…")
            }
            .font(.caption).foregroundStyle(.secondary)
        case .ready:
            Label("Модель загружена и готова", systemImage: "checkmark.circle.fill")
                .font(.caption).foregroundStyle(VocaTheme.success)
        case .failed(let message):
            Label("Ошибка: \(message)", systemImage: "exclamationmark.triangle.fill")
                .font(.caption).foregroundStyle(VocaTheme.error)
        }
    }

    private func modeSegment(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(LocalizedStringKey(title))
            .font(VocaTheme.fontBodyMedium)
            .padding(.horizontal, 14)
            .padding(.vertical, 7)
            .background(
                isSelected ? AnyShapeStyle(VocaTheme.accentGradient) : AnyShapeStyle(.quaternary.opacity(0.5)),
                in: RoundedRectangle(cornerRadius: VocaTheme.radiusSM)
            )
            .foregroundStyle(isSelected ? VocaTheme.textOnAccent : VocaTheme.textSecondary)
        }
        .buttonStyle(.plain)
    }

    /// Сокращение срока стирает записи безвозвратно, поэтому оно спрашивает
    /// подтверждение числом так же, как полная очистка истории. Промах мышью
    /// по строке «7 дней» иначе уносил бы месяцы расшифровок молча.
    private var retentionBinding: Binding<HistoryRetention> {
        Binding(
            get: { prefs.historyRetention },
            set: { newValue in
                let context = AppContainer.shared.mainContext
                let doomed = HistoryMaintenance.expiredCount(retention: newValue, in: context)
                guard doomed > 0 else {
                    prefs.historyRetention = newValue
                    return
                }
                pendingRetentionCount = doomed
                pendingRetention = newValue
            }
        )
    }

    private func themeIcon(_ item: AppTheme) -> String {
        switch item {
        case .auto: return "circle.lefthalf.filled"
        case .light: return "sun.max"
        case .dark: return "moon"
        }
    }

    #if !OFFLINE_ONLY
    private func saveKey() {
        let value = groqKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard ProviderKeys.set(value, for: .groq) else {
            keyError = String(localized: "Не удалось сохранить ключ. Проверьте доступ к Keychain.", locale: l10n.locale)
            return
        }
        keyError = nil
        savedKey = value
        groqKey = value
    }
    #endif

    // MARK: - Launch at login / Dock bindings

    private var launchAtLoginBinding: Binding<Bool> {
        Binding(
            get: { prefs.launchAtLogin },
            set: { newValue in
                do {
                    try LaunchAtLogin.set(newValue)
                    prefs.launchAtLogin = newValue
                    launchAtLoginError = nil
                } catch {
                    launchAtLoginError = String(
                        localized: "Не удалось изменить запуск при входе: \(error.localizedDescription)",
                        locale: l10n.locale
                    )
                    prefs.launchAtLogin = LaunchAtLogin.isEnabled
                }
            }
        )
    }

    private var showInDockBinding: Binding<Bool> {
        Binding(
            get: { prefs.showAppInTaskbar },
            set: { newValue in
                prefs.showAppInTaskbar = newValue
                NSApp.setActivationPolicy(newValue ? .regular : .accessory)
            }
        )
    }
}

private struct SettingsTab: View {
    let item: SettingsPage
    let isSelected: Bool
    let onSelect: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: onSelect) {
            Label(item.rawValue, systemImage: item.icon)
                .font(VocaTheme.fontCaptionMedium)
                .padding(.horizontal, VocaTheme.space3)
                .frame(height: 28)
                .contentShape(Rectangle())
                .background {
                    if isSelected {
                        Capsule().fill(VocaTheme.accentGradient)
                    } else if isHovered {
                        Capsule().fill(VocaTheme.surfaceElevated)
                    }
                }
        }
        .buttonStyle(.plain)
        .foregroundStyle(isSelected ? VocaTheme.textOnAccent : VocaTheme.textSecondary)
        .onHover { isHovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: VocaTheme.motionQuick), value: isHovered)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
