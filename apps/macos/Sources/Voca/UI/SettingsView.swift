import SwiftUI
import SwiftData
import AVFoundation

private enum SettingsPage: String, CaseIterable, Identifiable {
    case general = "Основные"
    case dictation = "Диктовка"
    case appearance = "Оформление"

    var id: Self { self }

    var icon: String {
        switch self {
        case .general: return "gearshape"
        case .dictation: return "waveform"
        case .appearance: return "circle.lefthalf.filled"
        }
    }
}

struct SettingsView: View {
    @State private var page: SettingsPage = .general
    @State private var launchAtLoginError: String?
    @State private var inputDevices = AudioInputDevices.inputDevices()

    private static let keyboardSettingsURL = "x-apple.systempreferences:com.apple.Keyboard-Settings.extension"
    @State private var pendingRetention: HistoryRetention?
    @State private var pendingRetentionCount = 0
    @State private var confirmingStreamingDownload = false
    @State private var confirmingGigaAMDownload = false
    @ObservedObject private var prefs = Preferences.shared
    @ObservedObject private var l10n = LocalizationManager.shared
    @AppStorage("theme") private var theme: AppTheme = .auto
    @AppStorage("recognition_language") private var recognitionLanguage: RecognitionLanguage = .auto
    @AppStorage("dictation_sound_effects") private var soundEffects = true
    @ObservedObject private var streaming = StreamingTranscriber.shared
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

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
        .alert("Загрузить модель живого ввода?", isPresented: $confirmingStreamingDownload) {
            Button("Загрузить") {
                prefs.liveStreaming = true
                // Через reload: он снимает запрет после расхождения сумм, а
                // каталог модели к этому моменту уже удалён проверкой.
                let isGigaAM = confirmingGigaAMDownload
                Task {
                    if isGigaAM {
                        await streaming.prepareGigaAM(allowDownload: true)
                    } else {
                        await streaming.reloadAfterIntegrityFailure()
                    }
                }
            }
            Button("Отмена", role: .cancel) {}
        } message: {
            let name = confirmingGigaAMDownload ? "GigaAM v4 Streaming" : "Nemotron Streaming"
            let bytes = confirmingGigaAMDownload ? StreamingTranscriber.gigaamSizeBytes : StreamingTranscriber.approximateSizeBytes
            Text("\(name) занимает примерно \(ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)). Загрузка идёт из интернета один раз, дальше модель работает без сети.")
        }
        .navigationTitle("Настройки")
        .task(id: prefs.recognitionModel) {
            if prefs.liveStreaming, prefs.recognitionModel == .gigaamV4 {
                await streaming.prepareGigaAM()
            }
        }
        .onAppear {
            // System state is the source of truth — the cached AppStorage
            // bool can drift (e.g. user removed Voca from Login Items by hand).
            prefs.launchAtLogin = LaunchAtLogin.isEnabled
            inputDevices = AudioInputDevices.inputDevices()
        }
        // Настройки встроены в главное окно и остаются открытыми, пока человек
        // подключает микрофон, поэтому список следит за устройствами сам.
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasConnectedNotification)) { _ in
            inputDevices = AudioInputDevices.inputDevices()
        }
        .onReceive(NotificationCenter.default.publisher(for: AVCaptureDevice.wasDisconnectedNotification)) { _ in
            inputDevices = AudioInputDevices.inputDevices()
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
            pageContainer(title: "Основные") {
                settingsGroup {
                    settingRow("Язык интерфейса") {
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
                }

                settingsGroup(title: "Запись") {
                    settingRow("Нажимать Enter после вставки") {
                        Toggle("", isOn: $prefs.autoSend).labelsHidden().toggleStyle(.switch)
                    }
                    rowDivider
                    settingRow("Звук начала и конца записи") {
                        Toggle("", isOn: $soundEffects).labelsHidden().toggleStyle(.switch)
                    }
                    rowDivider
                    settingRow("Ставить музыку на паузу") {
                        Toggle("", isOn: $prefs.pauseMediaWhileDictating).labelsHidden().toggleStyle(.switch)
                    }
                    rowDivider
                    settingRow("Микрофон") {
                        Picker("", selection: $prefs.microphoneUID) {
                            Text("Автоматически").tag("")
                            ForEach(inputDevices) { device in
                                Text(device.name).tag(device.uid)
                            }
                            if !prefs.microphoneUID.isEmpty,
                               !inputDevices.contains(where: { $0.uid == prefs.microphoneUID }) {
                                Text("Не подключён").tag(prefs.microphoneUID)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }

                settingsGroup(title: "История") {
                    settingRow("Хранить историю") {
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
                            "Записи не удаляются сами",
                            systemImage: "exclamationmark.triangle.fill"
                        )
                        .font(.caption)
                        .foregroundStyle(VocaTheme.warning)
                        .padding(14)
                    }
                }

                settingsGroup(title: "Запуск") {
                    settingRow("Открывать при входе в систему") {
                        Toggle("", isOn: launchAtLoginBinding).labelsHidden().toggleStyle(.switch)
                    }
                    rowDivider
                    settingRow("Иконка в Dock") {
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

                settingsGroup(title: "Клавиша диктовки") {
                    HotkeyRecorder(binding: .dictation)
                        .padding(14)
                    rowDivider
                    Text("Esc отменяет запись")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(14)
                    if GlobalHotkey.HotkeyConfig.decode(json: prefs.recordingHotkey)?.fn == true,
                       let keyboardSettings = URL(string: Self.keyboardSettingsURL) {
                        rowDivider
                        // Нажатие 🌐 macOS по умолчанию отдаёт эмодзи или своей
                        // диктовке, и они всплывали бы поверх каждой записи.
                        HStack {
                            Text("Отключите системное действие 🌐")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Spacer()
                            Link("Открыть настройки клавиатуры", destination: keyboardSettings)
                                .font(.caption)
                        }
                        .padding(14)
                    }
                }

                settingsGroup(title: "Вставить последнюю") {
                    HotkeyRecorder(binding: .pasteLast)
                        .padding(14)
                }

                settingsGroup(title: "Клавиша истории") {
                    HotkeyRecorder(binding: .history)
                        .padding(14)
                }
            }

        case .dictation:
            pageContainer(title: "Диктовка") {
                settingsGroup {
                    settingRow("Язык речи") {
                        Picker("", selection: $recognitionLanguage) {
                            ForEach(RecognitionLanguage.allCases, id: \.self) { language in
                                Text(LocalizedStringKey(language.displayName)).tag(language)
                            }
                        }
                        .labelsHidden()
                        .fixedSize()
                    }
                }

                settingsGroup(title: "Модель") {
                    ModelPickerSection()
                }

                settingsGroup(title: "Термины") {
                    let termsWork = prefs.recognitionModel.supportsTerms
                    VStack(alignment: .leading, spacing: 8) {
                        TextField("Qwen, Voca, OpenSpec", text: $prefs.dictationTerms, axis: .vertical)
                            .textFieldStyle(.roundedBorder)
                            .lineLimit(2...4)
                            .disabled(!termsWork)
                        Text(termsWork
                             ? "Через запятую"
                             : "\(prefs.recognitionModel.displayName) не поддерживает термины")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .padding(14)
                }

                settingsGroup {
                    settingRow("Печатать по ходу речи (бета)") {
                        Toggle("", isOn: liveStreamingBinding).labelsHidden().toggleStyle(.switch)
                    }
                    if prefs.liveStreaming {
                        streamingModelStatus
                            .padding(.horizontal, 14)
                            .padding(.bottom, 14)
                    }
                }
            }

        case .appearance:
            pageContainer(title: "Оформление") {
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
                    }
                    .padding(14)
                }
            }
        }
    }

    private func pageContainer<Content: View>(
        title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                Text(LocalizedStringKey(title)).font(.title2.weight(.semibold))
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
        @ViewBuilder control: () -> Control
    ) -> some View {
        HStack(spacing: 16) {
            Text(LocalizedStringKey(title)).font(.body.weight(.medium))
            Spacer(minLength: 20)
            control()
        }
        .padding(14)
    }

    private var rowDivider: some View {
        Divider().padding(.leading, 14)
    }

    /// Включение живого ввода при нескачанной модели сначала спрашивает
    /// подтверждение объёма: загрузка идёт только по явному согласию.
    private var liveStreamingBinding: Binding<Bool> {
        Binding(
            get: { prefs.liveStreaming },
            set: { newValue in
                guard newValue else {
                    prefs.liveStreaming = false
                    return
                }
                let isGigaAM = prefs.recognitionModel == .gigaamV4
                guard isGigaAM ? streaming.gigaamIsCached : streaming.modelsAreCached else {
                    confirmStreamingDownload()
                    return
                }
                prefs.liveStreaming = true
                if isGigaAM {
                    if case .failed = streaming.gigaamState {
                        confirmStreamingDownload()
                    } else {
                        Task { await streaming.prepareGigaAM() }
                    }
                    return
                }
                // После ошибки prepare() заперт или повторил бы тот же отказ:
                // явное включение человеком снимает запрет, как кнопка рядом.
                if case .failed = StreamingTranscriber.shared.state {
                    Task { await StreamingTranscriber.shared.reloadAfterIntegrityFailure() }
                } else {
                    Task { await StreamingTranscriber.shared.prepare() }
                }
            }
        )
    }

    private func confirmStreamingDownload() {
        confirmingGigaAMDownload = prefs.recognitionModel == .gigaamV4
        confirmingStreamingDownload = true
    }

    @ViewBuilder
    private var streamingModelStatus: some View {
        switch prefs.recognitionModel == .gigaamV4 ? streaming.gigaamState : streaming.state {
        case .notDownloaded:
            HStack(spacing: 8) {
                Label("Стриминговая модель не загружена", systemImage: "icloud.and.arrow.down")
                    .font(.caption).foregroundStyle(.secondary)
                Button("Загрузить") { confirmStreamingDownload() }
                    .controlSize(.small)
            }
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
            VStack(alignment: .leading, spacing: 6) {
                Label("Ошибка: \(message)", systemImage: "exclamationmark.triangle.fill")
                    .font(.caption).foregroundStyle(VocaTheme.error)
                    .fixedSize(horizontal: false, vertical: true)
                // Через reload, а не prepare: после расхождения контрольных
                // сумм повторная загрузка заперта до явной просьбы человека.
                Button("Загрузить заново") {
                    if prefs.recognitionModel == .gigaamV4 {
                        confirmStreamingDownload()
                    } else {
                        Task { await streaming.reloadAfterIntegrityFailure() }
                    }
                }
                .controlSize(.small)
            }
        }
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
