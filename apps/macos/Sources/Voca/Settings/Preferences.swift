import SwiftUI

/// Single source of truth for user preferences.
/// Maps all localStorage keys from the Tauri app to UserDefaults via @AppStorage.
@MainActor
final class Preferences: ObservableObject {
    static let shared = Preferences()
    private init() {}

    // MARK: - Language
    @AppStorage("language") var language: AppLanguage = .ru
    @AppStorage("recognition_language") var recognitionLanguage: RecognitionLanguage = .auto

    // MARK: - Theme
    @AppStorage("theme") var theme: AppTheme = .auto

    // MARK: - Dictation
    @AppStorage("auto_send") var autoSend: Bool = true
    // key="" means modifier-only mode (⌃⌥ held = record, released = stop)
    @AppStorage("recording_hotkey") var recordingHotkey: String = "{\"key\":\"\",\"ctrl\":true,\"alt\":true}"
    // A deliberate key combo (not modifier-only) that toggles the history window.
    // Default ⌃H; empty = disabled.
    @AppStorage("history_hotkey") var historyHotkey: String = "{\"key\":\"H\",\"ctrl\":true}"

    // MARK: - App
    @AppStorage("launch_at_login") var launchAtLogin: Bool = false
    @AppStorage("show_flow_bar_always") var showFlowBarAlways: Bool = true   // always visible (Wispr Flow style)
    @AppStorage("show_app_in_taskbar") var showAppInTaskbar: Bool = true

    // MARK: - Sound
    @AppStorage("dictation_sound_effects") var dictationSoundEffects: Bool = true
    @AppStorage("mute_music_while_dictating") var pauseMediaWhileDictating: Bool = true

    // MARK: - Microphone
    // Запись со встроенного микрофона, когда устройством ввода по умолчанию
    // стоит Bluetooth-гарнитура. Иначе macOS переводит наушники в гарнитурный
    // режим: звук становится моно и рвётся, а первая секунда записи теряется.
    @AppStorage("avoid_bluetooth_microphone") var avoidBluetoothMicrophone: Bool = true

    // MARK: - DictationMode
    @AppStorage("offline_mode") var offlineMode: Bool = false
    // Experimental: live streaming transcription (offline only) — shows a growing
    // partial transcript in the flow bar as you speak.
    @AppStorage("live_streaming") var liveStreaming: Bool = false
    @AppStorage("selected_speech_profile") var selectedSpeechProfile: String = "groq:whisper-large-v3-turbo"
    @AppStorage("groq_speech_model") var groqSpeechModel: String = "whisper-large-v3-turbo"
    @AppStorage("openai_speech_model") var openaiSpeechModel: String = "whisper-1"

    /// Единственное место, где решается, локальное распознавание или нет.
    /// В конфигурации ReleaseOffline онлайн-путь не скомпилирован вовсе,
    /// поэтому значение настройки на него не влияет.
    var usesLocalModel: Bool {
        #if OFFLINE_ONLY
        true
        #else
        offlineMode
        #endif
    }

    // MARK: - Модель распознавания
    /// Модель обычной диктовки. Модель живого ввода выбирается отдельно,
    /// потому что потоковый режим поддерживают не все модели.
    @AppStorage("recognition_model") var recognitionModelId: String = RecognitionModel.default.rawValue

    var recognitionModel: RecognitionModel {
        get { RecognitionModel(rawValue: recognitionModelId) ?? .default }
        set { recognitionModelId = newValue.rawValue }
    }

    /// Термины, которые модель иначе подменяет похожим по звучанию словом.
    /// Уходят в подсказку распознавания, разделитель произвольный.
    @AppStorage("dictation_terms") var dictationTerms: String = ""

    // MARK: - History
    /// Число дней хранения истории; 0 означает бессрочно. См. HistoryRetention.
    @AppStorage("history_retention_days") var historyRetentionDays: Int = HistoryRetention.default.rawValue

    var historyRetention: HistoryRetention {
        get { HistoryRetention(rawValue: historyRetentionDays) ?? .default }
        set { historyRetentionDays = newValue.rawValue }
    }

    /// Отличает значение по умолчанию от выбранного человеком: у @AppStorage
    /// эти два случая снаружи неразличимы.
    var hasChosenHistoryRetention: Bool {
        UserDefaults.standard.object(forKey: "history_retention_days") != nil
    }

    // MARK: - UI state
    @AppStorage("recording_overlay_position") var recordingOverlayPosition: String = ""
}

// MARK: - Enums

enum AppLanguage: String, CaseIterable {
    case ru, en

    var displayName: String {
        switch self {
        case .ru: return "Русский"
        case .en: return "English"
        }
    }
}

enum AppTheme: String, CaseIterable {
    case auto, dark, light

    var displayName: String {
        switch self {
        case .auto: return "Авто"
        case .dark: return "Тёмная"
        case .light: return "Светлая"
        }
    }

    /// nil = follow the system appearance
    var colorScheme: ColorScheme? {
        switch self {
        case .auto: return nil
        case .dark: return .dark
        case .light: return .light
        }
    }
}

enum RecognitionLanguage: String, CaseIterable {
    case auto, ru, en, de, fr, es

    var displayName: String {
        switch self {
        case .auto: return "Авто"
        case .ru: return "Русский"
        case .en: return "English"
        case .de: return "Deutsch"
        case .fr: return "Français"
        case .es: return "Español"
        }
    }

    var languageCode: String? {
        self == .auto ? nil : rawValue
    }
}
