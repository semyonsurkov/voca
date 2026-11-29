import SwiftUI
import SwiftData
import AppKit

@main
struct VocaApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var appDelegate
    @AppStorage("theme") private var theme: AppTheme = .auto
    @ObservedObject private var l10n = LocalizationManager.shared

    private let dictation: DictationModel

    init() {
        // Каталог манифестов задаёт приложение явно: `VocaEngine` не знает
        // про `Bundle.main`, чтобы движок вне бандла не проверял модели по
        // чужому каталогу. Строка идёт до создания `DictationModel` и до
        // `AppDelegate.applicationDidFinishLaunching`, откуда запускается
        // подготовка потоковой модели.
        ModelIntegrity.manifestsDirectory = Bundle.main.resourceURL
        // До первого обращения к GigaAM: ONNX Runtime иначе заводит базу
        // телеметрии Microsoft в домашнем каталоге и временный журнал.
        ONNXRuntimePrivacy.disableTelemetry()
        dictation = DictationModel()
    }

    var body: some Scene {
        Window("Voca", id: "main") {
            MainWindow()
                .environment(dictation)
                .modelContainer(AppContainer.shared)
                .vocaColorScheme(theme)
                .vocaLocale(l10n.language)
        }
        .windowToolbarStyle(.unifiedCompact)
        .defaultSize(width: 900, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {}
        }

        // Standard Preferences window — opened via ⚙ in flow bar or ⌘, shortcut
        Settings {
            SettingsView()
                .frame(width: 680, height: 620)
                .tint(VocaTheme.accent)
                .vocaColorScheme(theme)
                .vocaLocale(l10n.language)
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var onboardingWindow: NSWindow?
    private var onboardingObserver: NSObjectProtocol?
    private var toggleHistoryObserver: NSObjectProtocol?
    private var windowVisibilityObserver: NSObjectProtocol?
    private var windowCloseObserver: NSObjectProtocol?

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Раньше всего остального: перенесённое приложение перезапускается,
        // и текущему экземпляру незачем грузить модель и показывать онбординг.
        if AppRelocator.offerRelocationIfNeeded() { return }

        observeDockPresence()
        // Политика выставляется по уже открытым окнам: SwiftUI мог показать
        // окно до того, как подписка на видимость окон начала слушать.
        Self.syncDockPresence(excluding: nil)

        // Приложения на Chromium отдают сфокусированное поле только после
        // запроса, и строят дерево не мгновенно. Запрос идёт при переключении
        // на приложение, чтобы к моменту диктовки поле уже было видно.
        ActiveApp.watchForAccessibilityPreparation()

        // До того, как окно истории покажет записи: просроченного человек
        // видеть не должен.
        let context = AppContainer.shared.mainContext
        HistoryMaintenance.applyRetentionDefaultOnFirstRun(Preferences.shared, in: context)
        HistoryMaintenance.purgeExpiredEntries(retention: Preferences.shared.historyRetention, in: context)

        Task { @MainActor in
            let prefs = Preferences.shared
            let streaming = StreamingTranscriber.shared
            if prefs.liveStreaming, prefs.recognitionModel == .gigaamV4 {
                await streaming.prepareGigaAM()
                if streaming.gigaamState == .ready,
                   prefs.liveStreaming, prefs.recognitionModel == .gigaamV4 { return }
            }
            await SpeechRecognizer.shared.prepare(prefs.recognitionModel)
            // Warm the streaming model too, otherwise the first hotkey
            // press pays for loading it (~600 MB) and appears to hang.
            if prefs.liveStreaming, prefs.recognitionModel != .gigaamV4 {
                await streaming.prepare()
            }
        }

        if !UserDefaults.standard.bool(forKey: "onboarding_completed") {
            showOnboarding()
        }

        // Handled here rather than in a SwiftUI view: the delegate is always
        // alive, and window state is read from AppKit instead of a flag that
        // a missed onDisappear can leave stale.
        toggleHistoryObserver = NotificationCenter.default.addObserver(
            forName: .vocaToggleHistory,
            object: nil,
            queue: .main
        ) { _ in
            MainActor.assumeIsolated { Self.toggleHistoryWindow() }
        }
    }

    /// Bring the history window up, focus it if it is already open behind
    /// something, and close it when it is the window you are looking at.
    private static func toggleHistoryWindow() {
        let main = NSApp.windows.first {
            ($0.identifier?.rawValue.hasPrefix("main") ?? false) || $0.title == "Voca"
        }
        let showHistory = {
            NotificationCenter.default.post(
                name: .vocaOpenMainWindow, object: nil, userInfo: ["screen": "history"]
            )
        }

        guard let main, main.isVisible else {
            showHistory()
            NSApp.activateShowingWindow()
            return
        }
        if NSApp.isActive, main.isKeyWindow {
            main.close()
        } else {
            showHistory()
            NSApp.activateShowingWindow()
            main.makeKeyAndOrderFront(nil)
        }
    }

    private func showOnboarding() {
        // AppKit-hosted window — doesn't see Scene `.environment`, so the
        // language is fixed at creation time (see LocalizationManager doc).
        let language = Preferences.shared.language
        let theme = Preferences.shared.theme
        let hosting = NSHostingController(
            rootView: OnboardingView()
                .vocaLocale(language)
                .vocaColorScheme(theme)
        )
        let window = NSWindow(contentViewController: hosting)
        window.styleMask = [.titled, .closable, .fullSizeContentView]
        window.title = String(localized: "Добро пожаловать в Voca", locale: Locale(identifier: language.rawValue))
        window.titlebarAppearsTransparent = true
        window.backgroundColor = .windowBackgroundColor
        window.isReleasedWhenClosed = false
        window.setContentSize(NSSize(width: 520, height: 590))
        window.center()
        window.makeKeyAndOrderFront(nil)
        NSApp.activateShowingWindow()
        onboardingWindow = window

        onboardingObserver = NotificationCenter.default.addObserver(
            forName: .vocaOnboardingCompleted,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onboardingWindow?.close()
                self?.onboardingWindow = nil
                if let obs = self?.onboardingObserver {
                    NotificationCenter.default.removeObserver(obs)
                    self?.onboardingObserver = nil
                }
            }
        }
    }

    /// Иконка в Доке живёт, пока открыто хоть одно окно, как у Muesli: с
    /// закрытием последнего окна Voca остаётся работать в строке меню, а
    /// горящая иконка без окон выглядела бы так, будто закрытие не сработало.
    private func observeDockPresence() {
        windowVisibilityObserver = NotificationCenter.default.addObserver(
            // Видимость, а не фокус: окно, открытое из флоу-бара или строки
            // меню, появляется на экране, но ключевым становится не всегда, и
            // по didBecomeKey иконка в такой момент не возвращалась.
            forName: NSWindow.didChangeOcclusionStateNotification,
            object: nil,
            queue: .main
        ) { notification in
            // Notification не Sendable и в изоляцию главного актора не
            // передаётся, поэтому окно ищется по идентификатору.
            let windowID = (notification.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let window = NSApp.windows.first(where: { ObjectIdentifier($0) == windowID }),
                      Self.isAppWindow(window),
                      window.occlusionState.contains(.visible),
                      Preferences.shared.showAppInTaskbar,
                      NSApp.activationPolicy() != .regular else { return }
                NSApp.setActivationPolicy(.regular)
                // Страховка, ещё не подтверждённая запуском: у активного
                // приложения строка меню при смене политики может остаться
                // чужой. Если проверка покажет, что без вызова всё работает,
                // строку стоит убрать.
                NSApp.activate()
            }
        }
        windowCloseObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: nil,
            queue: .main
        ) { notification in
            let closingID = (notification.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let closing = NSApp.windows.first(where: { ObjectIdentifier($0) == closingID }),
                      Self.isAppWindow(closing) else { return }
                // На willClose закрываемое окно ещё видимо, поэтому оно
                // исключается из проверки явно.
                Self.syncDockPresence(excluding: closing)
            }
        }
    }

    private static func syncDockPresence(excluding closing: NSWindow?) {
        // Свёрнутое окно невидимо, но открыто: без иконки в Доке пропала бы
        // и его плитка, и вернуть окно можно было бы только из строки меню.
        let hasWindow = NSApp.windows.contains {
            $0 !== closing && ($0.isVisible || $0.isMiniaturized) && isAppWindow($0)
        }
        NSApp.setActivationPolicy(hasWindow && Preferences.shared.showAppInTaskbar ? .regular : .accessory)
    }

    /// Окна с заголовком: главное, настройки, онбординг. Флоу-бар и окно
    /// строки меню это панели, они Док не держат.
    private static func isAppWindow(_ window: NSWindow) -> Bool {
        window.styleMask.contains(.titled) && !(window is NSPanel)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        for url in urls where url.scheme == "voca" && url.host == "open-main" {
            let screen = URLComponents(url: url, resolvingAgainstBaseURL: false)?
                .queryItems?.first(where: { $0.name == "screen" })?.value
            NotificationCenter.default.post(
                name: .vocaOpenMainWindow,
                object: nil,
                userInfo: screen.map { ["screen": $0] }
            )
        }
    }

    // `open -a Voca` on a running instance (menu bar app, no Dock icon) —
    // show the main window instead of doing nothing
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        NotificationCenter.default.post(name: .vocaOpenMainWindow, object: nil)
        return false
    }
}
