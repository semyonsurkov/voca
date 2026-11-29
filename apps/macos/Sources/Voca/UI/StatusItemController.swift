import AppKit
import SwiftUI

/// Значок Voca в строке меню. Левый клик открывает панель, правый клик и
/// Control-клик открывают контекстное меню.
///
/// Построен на NSStatusItem, а не на MenuBarExtra: у MenuBarExtra нет
/// правого клика, и закрыть приложение можно было только через панель.
@MainActor
final class StatusItemController: NSObject, NSPopoverDelegate {
    static let shared = StatusItemController()

    private var item: NSStatusItem?
    private let popover = NSPopover()
    private weak var dictation: DictationModel?
    private var outsideClickMonitor: Any?

    private static let idleImage: NSImage = {
        let image = NSImage(resource: .menuBarIcon)
        image.isTemplate = true
        return image
    }()

    /// Строка меню красит любой шаблон в цвет текста, поэтому красный знак
    /// рисуется заранее отдельной картинкой, которая шаблоном не помечена.
    private static let recordingImage: NSImage = {
        let image = NSImage(size: idleImage.size, flipped: false) { rect in
            idleImage.draw(in: rect)
            NSColor.systemRed.set()
            rect.fill(using: .sourceAtop)
            return true
        }
        image.isTemplate = false
        return image
    }()

    func configure(dictation: DictationModel) {
        self.dictation = dictation

        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        guard let button = item.button else { return }
        button.image = Self.idleImage
        button.setAccessibilityLabel(Self.localized("Voca"))
        button.target = self
        button.action = #selector(buttonClicked)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])

        // Открывать окна умеет только SwiftUI-действие openWindow, а оно
        // доступно из смонтированного представления. Кнопка значка живёт всё
        // время работы приложения, поэтому слушатель висит в ней.
        let hook = NSHostingView(rootView: WindowOpener())
        hook.frame = .zero
        button.addSubview(hook)
        self.item = item

        // Окно панели принадлежит неактивному приложению, поэтому transient
        // не закрывает её по клику в чужом окне. Закрытие ведёт сам контроллер:
        // повторным кликом по значку и глобальным монитором кликов снаружи.
        popover.behavior = .applicationDefined
        popover.animates = true
        popover.delegate = self
        let hosting = NSHostingController(rootView: MenuBarPopoverRoot(dictation: dictation))
        // Высота панели меняется, пока она открыта: после диктовки появляется
        // последняя запись, приходят и уходят предупреждения о разрешениях.
        hosting.sizingOptions = .preferredContentSize
        popover.contentViewController = hosting

        observeRecording()
        closePopoverWhenAnotherWindowTakesFocus()
    }

    /// Ссылки панели открывают главное окно и настройки, и висящая поверх
    /// них панель заслоняла бы то, что человек только что открыл.
    private func closePopoverWhenAnotherWindowTakesFocus() {
        NotificationCenter.default.addObserver(
            forName: NSWindow.didBecomeKeyNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            let windowID = (notification.object as AnyObject?).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self, self.popover.isShown,
                    let popoverWindow = self.popover.contentViewController?.view.window,
                    ObjectIdentifier(popoverWindow) != windowID
                else { return }
                self.popover.performClose(nil)
            }
        }
    }

    func closePopover() {
        popover.performClose(nil)
    }

    // MARK: - Клики

    @objc private func buttonClicked(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else { return }
        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showMenu()
        } else {
            togglePopover(relativeTo: sender)
        }
    }

    private func togglePopover(relativeTo button: NSStatusBarButton) {
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            popover.contentViewController?.view.window?.makeKey()
            // Глобальный монитор не получает события своего приложения, так что
            // клик по значку остаётся за togglePopover и не закрывает дважды.
            outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
                matching: [.leftMouseDown, .rightMouseDown]
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.popover.performClose(nil) }
            }
        }
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        MainActor.assumeIsolated {
            if let outsideClickMonitor {
                NSEvent.removeMonitor(outsideClickMonitor)
                self.outsideClickMonitor = nil
            }
        }
    }

    // Меню собирается на каждый показ: заголовок первого пункта зависит от
    // того, идёт ли запись. Временное присваивание item.menu с performClick —
    // штатный способ показать меню у значка, сохранив левый клик за панелью.
    private func showMenu() {
        guard let item, let button = item.button else { return }
        popover.performClose(nil)

        let menu = NSMenu()
        let isRecording = dictation?.isRecording ?? false
        menu.addItem(menuItem(isRecording ? "Остановить запись" : "Начать диктовку", #selector(toggleRecording)))
        menu.items.last?.isEnabled = !(dictation?.isTranscribing ?? false)
        menu.addItem(.separator())
        menu.addItem(menuItem("История", #selector(openHistory)))
        menu.addItem(menuItem("Настройки…", #selector(openSettings), key: ","))
        menu.addItem(.separator())
        menu.addItem(menuItem("Выйти из Voca", #selector(quit), key: "q"))

        item.menu = menu
        button.performClick(nil)
        item.menu = nil
    }

    private func menuItem(_ title: String.LocalizationValue, _ action: Selector, key: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: Self.localized(title), action: action, keyEquivalent: key)
        item.target = self
        return item
    }

    private static func localized(_ value: String.LocalizationValue) -> String {
        String(localized: value, locale: LocalizationManager.currentLocale)
    }

    @objc private func toggleRecording() {
        guard let dictation else { return }
        Task {
            if dictation.isRecording {
                await dictation.stopRecording()
            } else {
                await dictation.startRecording()
            }
        }
    }

    @objc private func openHistory() {
        NotificationCenter.default.post(name: .vocaOpenMainWindow, object: nil, userInfo: ["screen": "history"])
    }

    @objc private func openSettings() {
        NotificationCenter.default.post(name: .vocaOpenSettings, object: nil)
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }

    // MARK: - Цвет значка

    private func observeRecording() {
        guard let dictation else { return }
        let isRecording = withObservationTracking {
            dictation.isRecording
        } onChange: { [weak self] in
            Task { @MainActor in self?.observeRecording() }
        }
        item?.button?.image = isRecording ? Self.recordingImage : Self.idleImage
        item?.button?.setAccessibilityLabel(Self.localized(isRecording ? "Voca, идёт запись" : "Voca"))
    }
}

/// Тема и язык читаются здесь, а не передаются снаружи: панель живёт всё
/// время работы приложения и должна следовать их смене в настройках.
private struct MenuBarPopoverRoot: View {
    let dictation: DictationModel
    @AppStorage("theme") private var theme: AppTheme = .auto
    @ObservedObject private var l10n = LocalizationManager.shared

    var body: some View {
        MenuBarView()
            .environment(dictation)
            .vocaColorScheme(theme)
            .vocaLocale(l10n.language)
            // Поведение панели ведёт контроллер, и Esc сам её больше не
            // закрывает; без этого с клавиатуры панель было не убрать.
            .onExitCommand { StatusItemController.shared.closePopover() }
    }
}

/// Невидимый слушатель запросов открыть главное окно или настройки.
private struct WindowOpener: View {
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        Color.clear
            .frame(width: 0, height: 0)
            .onReceive(NotificationCenter.default.publisher(for: .vocaOpenMainWindow)) { _ in
                StatusItemController.shared.closePopover()
                openWindow(id: "main")
                NSApp.activateShowingWindow()
            }
            .onReceive(NotificationCenter.default.publisher(for: .vocaOpenSettings)) { _ in
                StatusItemController.shared.closePopover()
                openWindow(id: "main")
                NSApp.activateShowingWindow()
                openSettings()
            }
    }
}
