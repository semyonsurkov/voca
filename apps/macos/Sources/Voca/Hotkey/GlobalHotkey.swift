import AppKit
import Carbon
import CoreGraphics
import os

/// Push-to-talk global hotkey using CGEvent tap.
///
/// Supports two modes:
/// - **Modifier-only** (default ⌃⌥): hold modifiers → start, release any → stop.
/// - **Key combo**: press key+modifiers → start, release key (any mod state) → stop.
///
/// Requires Accessibility + Input Monitoring permissions.
/// @unchecked Sendable — isHeld and escapeArmed are protected by NSLock, and
/// callbacks run on CFRunLoopGetMain() (main thread). Installing and tearing
/// down the tap (eventTap, runLoopSource) happens on the main actor only:
/// both the retry loop and the health check call start()/stop() from there.
final class GlobalHotkey: @unchecked Sendable {
    static let shared = GlobalHotkey()
    private let keyState: @Sendable (CGKeyCode) -> Bool

    init(keyState: @escaping @Sendable (CGKeyCode) -> Bool = { CGEventSource.keyState(.hidSystemState, key: $0) }) {
        self.keyState = keyState
    }

    var onKeyDown: (() -> Void)?
    var onKeyUp: (() -> Void)?
    /// Fired when Escape is pressed while `escapeArmed` — cancels dictation.
    var onCancel: (() -> Void)?
    /// Fired once per press when the (optional) history hotkey combo matches.
    var onHistoryToggle: (() -> Void)?
    var onPasteLast: (() -> Void)?
    /// Fired when a real keystroke or click (not one Voca synthesised) arrives.
    /// Live typing uses it to stop editing a field the user took over.
    var onForeignInput: (() -> Void)?

    /// True once the CGEvent tap is installed. Stays false when start()
    /// bails out on missing Accessibility trust — callers use this to retry.
    var isRunning: Bool { eventTap != nil }

    /// Выданы ли системные разрешения, без которых перехватчик не работает.
    /// Читается интерфейсом, чтобы человек видел причину молчащего хоткея.
    var accessibilityGranted: Bool { AXIsProcessTrusted() }
    var inputMonitoringGranted: Bool { CGPreflightListenEventAccess() }

    /// Показывает системный запрос на Мониторинг ввода и добавляет приложение
    /// в список настроек. Без этого человеку пришлось бы искать Voca там
    /// вручную, а система сама о разрешении не спрашивает.
    @discardableResult
    func requestInputMonitoring() -> Bool {
        CGRequestListenEventAccess()
    }

    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?

    /// Which physical modifier keys a modifier-only combo must match.
    enum Side: String { case any, left, right }

    // Default: ⌃⌥ modifier-only (no triggerKeyCode = modifier-only mode)
    private var modifierFlags: CGEventFlags = [.maskControl, .maskAlternate]
    private var triggerKeyCode: CGKeyCode? = nil
    private var requiredSide: Side = .any
    /// Device-dependent flag bits the pressed modifiers must match exactly
    /// when `requiredSide != .any` (left/right distinction lives only in
    /// these bits, not in the side-agnostic `CGEventFlags` masks).
    private var requiredDeviceMask: UInt64 = 0

    // Optional second binding: a deliberate key combo that toggles history.
    private var historyModifierFlags: CGEventFlags = []
    private var historyTriggerKeyCode: CGKeyCode? = nil
    private var pasteLastModifierFlags: CGEventFlags = []
    private var pasteLastTriggerKeyCode: CGKeyCode? = nil

    // NSLock guards isHeld — written from C callback on main thread,
    // read/written from start()/stop() on main thread.
    private let lock = NSLock()
    /// До какого момента смена модификаторов игнорируется.
    ///
    /// Когда приложение печатает в чужое поле, оно шлёт нажатия без
    /// модификаторов, а система в ответ сама снимает физически удерживаемые
    /// ⌃⌥ отдельным событием. Это событие не наше и подписи не несёт, поэтому
    /// выглядит как настоящее отпускание и обрывало запись на полуслове.
    private var _syntheticInputUntil: CFAbsoluteTime = 0
    private var _foreignInputRevision: UInt64 = 0
    var foreignInputRevision: UInt64 { lock.withLock { _foreignInputRevision } }
    private var releaseMonitor: Task<Void, Never>?
    private var _isHeld = false
    private var isHeld: Bool {
        get { lock.withLock { _isHeld } }
        set { lock.withLock { _isHeld = newValue } }
    }

    // Одиночная Fn. На MacBook Fn со стрелкой даёт Home, End и листание, с
    // F-клавишей яркость и громкость, поэтому запись по одной Fn стартует не
    // сразу, а после паузы, если за это время не нажали ничего другого. Иначе
    // каждая такая навигация мигала бы записью: звук, пауза музыки, микрофон.
    private static let fnSoloStartDelay: Duration = .milliseconds(200)
    // Код, который клавиша 🌐 на части клавиатур шлёт собственным keyDown,
    // когда у неё включено системное действие. Это сама Fn, а не сочетание.
    private static let globeKeyCode: CGKeyCode = 0xB3
    private var _fnPendingGeneration: UInt64 = 0
    private var _fnPending = false
    // После сочетания с Fn повторный старт ждёт отпускания Fn: иначе запись
    // начиналась бы заново, как только отпущена вторая клавиша.
    private var _fnBlockedUntilRelease = false

    private var isSoloFn: Bool { triggerKeyCode == nil && modifierFlags == .maskSecondaryFn }

    /// Окно нечувствительности к смене модификаторов, пока приложение печатает.
    private static let syntheticInputWindow: CFAbsoluteTime = 0.12

    /// Вызывается перед отправкой своих нажатий.
    func beginSyntheticInput() {
        lock.withLock { _syntheticInputUntil = CFAbsoluteTimeGetCurrent() + Self.syntheticInputWindow }
    }

    private var isWithinSyntheticInput: Bool {
        lock.withLock { CFAbsoluteTimeGetCurrent() < _syntheticInputUntil }
    }

    // While armed, Escape is consumed and fires onCancel (set by
    // DictationModel for the duration of a recording).
    private var _escapeArmed = false
    var escapeArmed: Bool {
        get { lock.withLock { _escapeArmed } }
        set { lock.withLock { _escapeArmed = newValue } }
    }

    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "GlobalHotkey")

    // MARK: - Start / Stop

    func start() {
        guard AXIsProcessTrusted() else {
            logger.notice("Hotkey not installed: Accessibility not trusted")
            return
        }
        // Accessibility alone is not sufficient for a session-level key/flags
        // tap — Input Monitoring is a separate TCC grant. Logged explicitly
        // so a "tap installed but never delivers events" failure is
        // diagnosable instead of looking like a code bug.
        if !CGPreflightListenEventAccess() {
            logger.notice("Hotkey installing without Input Monitoring: tap will stay silent")
        }
        guard eventTap == nil else { return }

        // Listen to keyDown + keyUp + flagsChanged
        // leftMouseDown is included only to notice the user clicking into a
        // field mid-dictation; it is never consumed.
        let mask: CGEventMask =
            (1 << CGEventType.keyDown.rawValue)
            | (1 << CGEventType.keyUp.rawValue)
            | (1 << CGEventType.flagsChanged.rawValue)
            | (1 << CGEventType.leftMouseDown.rawValue)
            | (1 << CGEventType.rightMouseDown.rawValue)
            | (1 << CGEventType.otherMouseDown.rawValue)

        let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .defaultTap,
            eventsOfInterest: mask,
            // C callback — runs on CFRunLoopGetMain(), so always on main thread.
            // CGEvent is non-Sendable so we can't use MainActor.assumeIsolated here;
            // isHeld is guarded by NSLock instead.
            callback: { _, type, event, refcon -> Unmanaged<CGEvent>? in
                guard let refcon else { return Unmanaged.passUnretained(event) }
                let hotkey = Unmanaged<GlobalHotkey>.fromOpaque(refcon).takeUnretainedValue()
                return hotkey.handleEvent(type: type, event: event)
            },
            userInfo: Unmanaged.passUnretained(self).toOpaque()
        )

        guard let tap else {
            logger.error("Hotkey tap creation failed")
            return
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)
        eventTap = tap
        logger.notice("Hotkey tap installed")
        runLoopSource = source
        // A non-nil tap is not necessarily a healthy one — macOS can install
        // a tap that never actually delivers events (TCC identity edge
        // cases, see GlobalHotkey doc comment). Log the real enabled state
        // instead of trusting tapCreate's return value alone.
        logger.info(
            "GlobalHotkey started (modifier-only=\(self.triggerKeyCode == nil), tapEnabled=\(CGEvent.tapIsEnabled(tap: tap)))"
        )
        startHealthCheck()
    }

    func stop() {
        resetSoloFnState()
        releaseMonitor?.cancel()
        releaseMonitor = nil
        healthCheckTask?.cancel()
        healthCheckTask = nil
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
        }
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
        }
        eventTap = nil
        runLoopSource = nil
        if isHeld {
            isHeld = false
            Task { @MainActor in self.onKeyUp?() }
        }
    }

    // MARK: - Health check
    //
    // A tap can go silently inert without ever firing
    // .tapDisabledByTimeout/.tapDisabledByUserInput (observed: "GlobalHotkey
    // started" logged, yet not a single keyDown/flagsChanged ever reached
    // handleEvent for the tap's entire lifetime). Poll tapIsEnabled and
    // force a full reinstall when it's found unhealthy — cheaper than
    // debugging a callback that may just never come.
    private var healthCheckTask: Task<Void, Never>?

    private func startHealthCheck() {
        healthCheckTask?.cancel()
        // На главном акторе: с тех пор как цикл повторных попыток сам
        // переустанавливает перехватчик, eventTap мутируется с двух сторон,
        // и проверка здоровья из пула потоков гонялась бы с ним.
        healthCheckTask = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 5_000_000_000)
                guard let self, let tap = self.eventTap else { return }
                if !CGEvent.tapIsEnabled(tap: tap) {
                    self.logger.notice("Hotkey tap found disabled by health check, reinstalling")
                    self.stop()
                    self.start()
                    return
                }
            }
        }
    }

    /// Сколько подряд отрицательных чтений физического состояния нужно,
    /// прежде чем считать клавиши отпущенными. Виртуальная HID-клавиатура
    /// (например, у Karabiner-Elements) время от времени отдаёт одно ложное
    /// «отпущено» на непрерывно зажатых модификаторах: без этого запасного
    /// счётчика такое случайное чтение обрывало запись через один тик опроса.
    private static let physicalReleaseConfirmations = 2

    /// Перепроверяет физическое состояние клавиш, пока действует окно
    /// нечувствительности к синтетическому вводу. Опрос запускается не с
    /// начала удержания, а только когда `flagsChanged` от системной реакции
    /// на печать реально подавлен: вне печати обычная обработка `flagsChanged`
    /// и так видит отпускание без опроса, а постоянный фоновый опрос на
    /// стороннем виртуальном HID-устройстве (Karabiner) ложно решал, что
    /// клавиши отпущены, через десятки миллисекунд после настоящего нажатия.
    private func monitorPhysicalRelease() {
        guard releaseMonitor == nil else { return }
        releaseMonitor = Task { @MainActor [weak self] in
            var misses = 0
            while !Task.isCancelled {
                guard !Task.isCancelled, let self else { return }
                guard self.isHeld else {
                    self.releaseMonitor = nil
                    return
                }
                guard self.isWithinSyntheticInput else {
                    // Окно печати закрылось без подтверждённого отпускания —
                    // дальше снова доверяем обычным событиям flagsChanged.
                    self.releaseMonitor = nil
                    return
                }
                if self.physicalBindingIsHeld() {
                    misses = 0
                    continue
                }
                misses += 1
                if misses >= Self.physicalReleaseConfirmations {
                    self.isHeld = false
                    self.releaseMonitor = nil
                    self.onKeyUp?()
                    return
                }
                // Первый опрос должен попасть в окно синтетической печати.
                // Если ждать здесь 50 мс, второй необходимый для защиты от
                // сбоя виртуальной HID-пары опрос оказывается на границе
                // 120-миллисекундного окна и иногда не выполняется вовсе.
                try? await Task.sleep(for: .milliseconds(50))
            }
        }
    }

    private func physicalBindingIsHeld() -> Bool {
        let pairs: [(CGEventFlags, CGKeyCode, CGKeyCode)] = [
            (.maskControl, CGKeyCode(kVK_Control), CGKeyCode(kVK_RightControl)),
            (.maskAlternate, CGKeyCode(kVK_Option), CGKeyCode(kVK_RightOption)),
            (.maskShift, CGKeyCode(kVK_Shift), CGKeyCode(kVK_RightShift)),
            (.maskCommand, CGKeyCode(kVK_Command), CGKeyCode(kVK_RightCommand)),
        ]
        for (flag, left, right) in pairs where modifierFlags.contains(flag) {
            let leftHeld = keyState(left)
            let rightHeld = keyState(right)
            switch requiredSide {
            case .left: if !leftHeld { return false }
            case .right: if !rightHeld { return false }
            case .any: if !leftHeld && !rightHeld { return false }
            }
        }
        if modifierFlags.contains(.maskSecondaryFn), !keyState(CGKeyCode(kVK_Function)) {
            return false
        }
        if let triggerKeyCode {
            return keyState(triggerKeyCode)
        }
        return true
    }

    // MARK: - Одиночная Fn

    private func handleSoloFnFlags(_ event: CGEvent) {
        let fnDown = event.flags.contains(.maskSecondaryFn)
        guard fnDown else {
            lock.withLock {
                _fnPending = false
                _fnBlockedUntilRelease = false
            }
            if isHeld {
                isHeld = false
                Task { @MainActor in self.onKeyUp?() }
                logger.notice("Hotkey STOP (fn)")
            }
            return
        }
        guard modifierOnlyMatches(event) else {
            abortSoloFn(reason: "fn combined with a modifier")
            return
        }
        let generation: UInt64? = lock.withLock {
            guard !_isHeld, !_fnPending, !_fnBlockedUntilRelease else { return nil }
            _fnPending = true
            _fnPendingGeneration &+= 1
            return _fnPendingGeneration
        }
        guard let generation else { return }
        Task { [weak self] in
            try? await Task.sleep(for: Self.fnSoloStartDelay)
            self?.startSoloFnIfStillPending(generation)
        }
    }

    private func startSoloFnIfStillPending(_ generation: UInt64) {
        let fnStillHeld = keyState(CGKeyCode(kVK_Function))
        let start: Bool = lock.withLock {
            guard _fnPending, _fnPendingGeneration == generation else { return false }
            _fnPending = false
            guard fnStillHeld, !_fnBlockedUntilRelease else { return false }
            _isHeld = true
            return true
        }
        guard start else { return }
        Task { @MainActor in self.onKeyDown?() }
        logger.notice("Hotkey START (fn)")
    }

    /// Отпускание Fn могло потеряться, пока перехватчик был выключен, и без
    /// сброса первое следующее нажатие одиночной Fn проглатывалось бы молча.
    private func resetSoloFnState() {
        lock.withLock {
            _fnPending = false
            _fnBlockedUntilRelease = false
        }
    }

    /// Снимает отложенный старт, отменяет начатую запись и запрещает новый
    /// старт до отпускания Fn.
    private func abortSoloFn(reason: StaticString) {
        let wasHeld: Bool = lock.withLock {
            _fnPending = false
            _fnBlockedUntilRelease = true
            let held = _isHeld
            _isHeld = false
            return held
        }
        guard wasHeld else { return }
        Task { @MainActor in self.onCancel?() }
        logger.notice("Hotkey CANCEL (\(reason, privacy: .public))")
    }

    // MARK: - Side detection
    //
    // CGEventFlags masks (.maskCommand etc.) are side-agnostic. Left/right is
    // carried only by the device-dependent bits in the raw flags value, so a
    // side-specific modifier-only combo matches against those bits instead.

    // Device-dependent modifier bits (IOLLEvent NX_DEVICE*KEYMASK).
    private enum DeviceMask {
        static let lctrl: UInt64 = 0x0000_0001
        static let lshift: UInt64 = 0x0000_0002
        static let rshift: UInt64 = 0x0000_0004
        static let lcmd: UInt64 = 0x0000_0008
        static let rcmd: UInt64 = 0x0000_0010
        static let lalt: UInt64 = 0x0000_0020
        static let ralt: UInt64 = 0x0000_0040
        static let rctrl: UInt64 = 0x0000_2000
        static let all: UInt64 = lctrl | lshift | rshift | lcmd | rcmd | lalt | ralt | rctrl
    }
    /// All eight left/right device-modifier bits — isolates the side bits.
    private static let allDeviceMask = DeviceMask.all

    /// Builds the device-bit mask a side-specific config must match exactly.
    private static func deviceMask(ctrl: Bool, meta: Bool, alt: Bool, shift: Bool, side: Side) -> UInt64 {
        var mask: UInt64 = 0
        switch side {
        case .left:
            if ctrl { mask |= DeviceMask.lctrl }
            if meta { mask |= DeviceMask.lcmd }
            if alt { mask |= DeviceMask.lalt }
            if shift { mask |= DeviceMask.lshift }
        case .right:
            if ctrl { mask |= DeviceMask.rctrl }
            if meta { mask |= DeviceMask.rcmd }
            if alt { mask |= DeviceMask.ralt }
            if shift { mask |= DeviceMask.rshift }
        case .any:
            break
        }
        return mask
    }

    /// True when the currently pressed physical modifiers exactly match a
    /// modifier-only config. For `.any` this is exact equality on the relevant
    /// masks (so a lone ⌘ no longer fires on ⌘C); for `.left`/`.right` it is
    /// exact equality on the device-dependent side bits.
    private func modifierOnlyMatches(_ event: CGEvent) -> Bool {
        if requiredSide == .any {
            // Fn учитывается, только если входит в сочетание: на MacBook она
            // соседствует с ⌃, и случайное касание не должно мешать ⌃⌥.
            var relevant: CGEventFlags = [.maskControl, .maskCommand, .maskAlternate, .maskShift]
            if modifierFlags.contains(.maskSecondaryFn) { relevant.insert(.maskSecondaryFn) }
            return event.flags.intersection(relevant) == modifierFlags.intersection(relevant)
        }
        return (event.flags.rawValue & Self.allDeviceMask) == requiredDeviceMask
    }

    /// Reports input that came from the user rather than from `LiveTyper`,
    /// which stamps its own events so they can be told apart here.
    private func reportForeignInput(_ event: CGEvent) {
        guard event.getIntegerValueField(.eventSourceUserData) != LiveTyper.eventSignature else { return }
        lock.withLock { _foreignInputRevision &+= 1 }
        Task { @MainActor in self.onForeignInput?() }
    }

    /// Клики по плавающей панели Voca останавливают запись, но не означают,
    /// что человек забрал поле ввода у диктовки.
    private func targetsVoca(_ event: CGEvent) -> Bool {
        event.getIntegerValueField(.eventTargetUnixProcessID) == Int64(ProcessInfo.processInfo.processIdentifier)
    }

    // MARK: - Event handling
    //
    // Границы перехвата, которые здесь соблюдаются и проверяются чтением
    // одного этого метода:
    //
    // 1. Из события читаются код клавиши, биты модификаторов, признак
    //    автоповтора и поле `.eventSourceUserData`, по которому отличается
    //    ввод, синтезированный самим приложением через LiveTyper. Содержимое
    //    ввода (`keyboardEventUnicodeString`) не читается нигде в проекте.
    // 2. Ничего не накапливается: между событиями живут только признак
    //    удержания горячей клавиши и флаг взведённого Esc.
    // 3. На диск и в сеть отсюда не уходит ничего.
    // 4. Событие подавляется (`return nil`) только для своих сочетаний:
    //    взведённый Esc, настроенные сочетания истории и «Вставить
    //    последнюю», а также нажатие и отпускание настроенной клавиши
    //    диктовки. Во всех остальных случаях событие возвращается системе
    //    без изменений.

    func handleEvent(
        type: CGEventType,
        event: CGEvent
    ) -> Unmanaged<CGEvent>? {
        // События, которые приложение синтезировало само, в разборе горячей
        // клавиши не участвуют.
        //
        // Живая печать шлёт нажатия со своим набором модификаторов, и
        // перехватчик принимал их за отпускание удерживаемых клавиш: запись
        // обрывалась через полсекунды после начала, ровно когда в поле
        // появлялись первые напечатанные слова.
        if event.getIntegerValueField(.eventSourceUserData) == LiveTyper.eventSignature {
            return Unmanaged.passUnretained(event)
        }

        // Only examine modifier bits we care about
        let relevantMask: CGEventFlags = [.maskControl, .maskCommand, .maskAlternate, .maskShift]
        let currentFlags = event.flags.intersection(relevantMask)
        let requiredFlags = modifierFlags.intersection(relevantMask)
        let allModsPressed = currentFlags.isSuperset(of: requiredFlags)

        switch type {
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            if !targetsVoca(event) { reportForeignInput(event) }
            return Unmanaged.passUnretained(event)

        case .flagsChanged:
            // Пока идёт своя печать, снятие модификаторов делает система, а не
            // человек, и останавливать запись по нему нельзя. Но это же
            // событие может оказаться настоящим отпусканием, которое пришлось
            // на неудачный момент — поэтому именно здесь, а не с начала
            // удержания, включается перепроверка физического состояния.
            if isWithinSyntheticInput {
                if isHeld { monitorPhysicalRelease() }
                return Unmanaged.passUnretained(event)
            }
            if isSoloFn {
                handleSoloFnFlags(event)
                return Unmanaged.passUnretained(event)
            }
            if triggerKeyCode == nil {
                // Modifier-only mode: press = start, release any required mod = stop
                let modOnly = modifierOnlyMatches(event)
                if modOnly && !isHeld {
                    isHeld = true
                    Task { @MainActor in self.onKeyDown?() }
                    logger.notice("Hotkey START (modifier-only)")
                    logger.debug("Modifier state at start: \(currentFlags.rawValue)")
                } else if !modOnly && isHeld {
                    isHeld = false
                    Task { @MainActor in self.onKeyUp?() }
                    logger.notice("Hotkey STOP (modifier-only)")
                }
            } else {
                // Key-combo mode: stop if required modifiers are released while held
                if !allModsPressed && isHeld {
                    isHeld = false
                    Task { @MainActor in self.onKeyUp?() }
                    logger.notice("Hotkey STOP (modifier released)")
                }
            }
            return Unmanaged.passUnretained(event)

        case .keyDown:
            let pressedKeyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            if pressedKeyCode == CGKeyCode(kVK_Escape), escapeArmed {
                escapeArmed = false
                Task { @MainActor in self.onCancel?() }
                logger.notice("Hotkey CANCEL (escape)")
                return nil  // consume — don't leak Esc into the frontmost app
            }
            // Optional history-toggle combo — fires once per press (ignores
            // auto-repeat) and requires an exact modifier match.
            if let hKey = historyTriggerKeyCode, !historyModifierFlags.isEmpty,
                pressedKeyCode == hKey,
                event.getIntegerValueField(.keyboardEventAutorepeat) == 0
            {
                let relevant: CGEventFlags = [.maskControl, .maskCommand, .maskAlternate, .maskShift]
                if event.flags.intersection(relevant) == historyModifierFlags.intersection(relevant) {
                    Task { @MainActor in self.onHistoryToggle?() }
                    logger.notice("Hotkey history toggle")
                    return nil  // consume
                }
            }
            if let pKey = pasteLastTriggerKeyCode, !pasteLastModifierFlags.isEmpty,
                pressedKeyCode == pKey,
                event.getIntegerValueField(.keyboardEventAutorepeat) == 0
            {
                let relevant: CGEventFlags = [.maskControl, .maskCommand, .maskAlternate, .maskShift]
                if event.flags.intersection(relevant) == pasteLastModifierFlags.intersection(relevant) {
                    Task { @MainActor in self.onPasteLast?() }
                    logger.notice("Hotkey paste last")
                    return nil  // consume
                }
            }
            // Fn с другой клавишей это системное сочетание, а не диктовка:
            // отложенный старт снимается, начатая запись отменяется, а само
            // нажатие уходит в систему.
            if isSoloFn, pressedKeyCode != CGKeyCode(kVK_Function), pressedKeyCode != Self.globeKeyCode {
                abortSoloFn(reason: "fn combined with another key")
                return Unmanaged.passUnretained(event)
            }
            guard let keyCode = triggerKeyCode else {
                reportForeignInput(event)
                return Unmanaged.passUnretained(event)
            }
            let eventKeyCode = pressedKeyCode
            if eventKeyCode == keyCode, isHeld { return nil }
            guard eventKeyCode == keyCode, allModsPressed, !isHeld else {
                reportForeignInput(event)
                return Unmanaged.passUnretained(event)
            }
            isHeld = true
            Task { @MainActor in self.onKeyDown?() }
            logger.notice("Hotkey START (key combo)")
            return nil  // consume event

        case .keyUp:
            guard let keyCode = triggerKeyCode else {
                return Unmanaged.passUnretained(event)
            }
            let eventKeyCode = CGKeyCode(event.getIntegerValueField(.keyboardEventKeycode))
            // Stop on key-up regardless of current modifier state
            guard eventKeyCode == keyCode, isHeld else {
                return Unmanaged.passUnretained(event)
            }
            isHeld = false
            Task { @MainActor in self.onKeyUp?() }
            logger.notice("Hotkey STOP (key combo)")
            return nil  // consume event

        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // macOS disables a tap that's slow to respond (or via user
            // action) and never re-enables it on its own — without this the
            // hotkey silently stops responding until the app restarts.
            if let tap = eventTap {
                CGEvent.tapEnable(tap: tap, enable: true)
                logger.notice(
                    "Hotkey tap disabled by system (\(String(describing: type), privacy: .public)), re-enabled")
            }
            // Отключение перехватчика съедает отпускание клавиш, если оно
            // случилось в это время. Без сброса приложение остаётся уверенным,
            // что клавиши держат, и следующее нажатие не даёт старта: со
            // стороны выглядит как переставшая работать горячая клавиша.
            resetSoloFnState()
            if isHeld {
                isHeld = false
                logger.notice("Held state reset after tap interruption")
                Task { @MainActor in self.onKeyUp?() }
            }
            return Unmanaged.passUnretained(event)

        default:
            break
        }
        return Unmanaged.passUnretained(event)
    }

    // MARK: - Hotkey configuration

    struct HotkeyConfig: Codable {
        var key: String = ""  // "" = modifier-only mode
        var ctrl: Bool = false
        var meta: Bool = false
        var alt: Bool = false
        var shift: Bool = false
        // Клавиша Fn (🌐). Боковых вариантов у неё нет, side для неё всегда any.
        var fn: Bool = false
        // "any" | "left" | "right" — physical side for a modifier-only combo.
        var side: String = "any"

        /// An unset combo. Defining `init(from:)` below removes the memberwise
        /// default, which callers need for a "nothing bound" config.
        init() {}

        // Stored JSON may omit fields (e.g. the default value has no
        // meta/shift/side), so every key decodes as optional with a fallback.
        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            key = try c.decodeIfPresent(String.self, forKey: .key) ?? ""
            ctrl = try c.decodeIfPresent(Bool.self, forKey: .ctrl) ?? false
            meta = try c.decodeIfPresent(Bool.self, forKey: .meta) ?? false
            alt = try c.decodeIfPresent(Bool.self, forKey: .alt) ?? false
            shift = try c.decodeIfPresent(Bool.self, forKey: .shift) ?? false
            fn = try c.decodeIfPresent(Bool.self, forKey: .fn) ?? false
            side = try c.decodeIfPresent(String.self, forKey: .side) ?? "any"
        }

        var isEmpty: Bool { !(ctrl || meta || alt || shift || fn) && key.isEmpty }

        /// Короткая подпись в порядке меню macOS: ⌃⌥⇧⌘, затем fn и клавиша.
        var shortLabel: String {
            var label = ""
            if ctrl { label += "⌃" }
            if alt { label += "⌥" }
            if shift { label += "⇧" }
            if meta { label += "⌘" }
            if fn { label += label.isEmpty ? "fn" : " fn" }
            if !key.isEmpty { label += key == "SPACE" ? "Space" : key }
            return label
        }

        /// Сохранённая настройка; `nil` при битой или пустой, тогда действует умолчание.
        static func decode(json: String) -> HotkeyConfig? {
            guard let data = json.data(using: .utf8),
                let config = try? JSONDecoder().decode(HotkeyConfig.self, from: data),
                !config.isEmpty
            else { return nil }
            return config
        }

        /// Подпись сохранённой клавиши диктовки для интерфейса; при битой
        /// настройке показывает умолчание, которое тогда и действует.
        static func label(forJSON json: String) -> String {
            decode(json: json)?.shortLabel ?? "⌃⌥"
        }
    }

    /// Parses a stored JSON config and applies it. Invalid JSON keeps
    /// the current (default ⌃⌥ modifier-only) configuration.
    func applyConfigJSON(_ json: String) {
        guard let data = json.data(using: .utf8),
            let config = try? JSONDecoder().decode(HotkeyConfig.self, from: data),
            !config.isEmpty
        else {
            logger.warning("GlobalHotkey: некорректный или пустой JSON конфига — оставлен дефолт ⌃⌥")
            return
        }
        applyConfig(config)
    }

    func applyConfig(_ config: HotkeyConfig) {
        modifierFlags = Self.flags(from: config)
        triggerKeyCode = config.key.isEmpty ? nil : keyCodeForString(config.key)
        // Side only applies to modifier-only combos; ignore it for key combos.
        requiredSide = (triggerKeyCode == nil ? Side(rawValue: config.side) : nil) ?? .any
        requiredDeviceMask = Self.deviceMask(
            ctrl: config.ctrl, meta: config.meta, alt: config.alt, shift: config.shift, side: requiredSide
        )
        logger.info(
            "Hotkey reconfigured: key=\(config.key) ctrl=\(config.ctrl) meta=\(config.meta) alt=\(config.alt) fn=\(config.fn) side=\(config.side)"
        )
    }

    /// Сочетание «Вставить последнюю»; пустая или битая настройка его выключает.
    func applyPasteLastConfigJSON(_ json: String) {
        guard let config = HotkeyConfig.decode(json: json),
            !config.key.isEmpty,
            let keyCode = keyCodeForString(config.key),
            config.ctrl || config.meta || config.alt || config.shift
        else {
            pasteLastTriggerKeyCode = nil
            pasteLastModifierFlags = []
            logger.info("Paste-last hotkey disabled")
            return
        }
        pasteLastTriggerKeyCode = keyCode
        pasteLastModifierFlags = Self.flags(from: config)
        logger.info("Paste-last hotkey set: key=\(config.key)")
    }

    /// Applies (or clears) the optional history-toggle combo. Empty/invalid
    /// JSON or a modifier-only combo disables it — history needs a real key.
    func applyHistoryConfigJSON(_ json: String) {
        guard let data = json.data(using: .utf8),
            let config = try? JSONDecoder().decode(HotkeyConfig.self, from: data),
            !config.key.isEmpty,
            let keyCode = keyCodeForString(config.key),
            config.ctrl || config.meta || config.alt || config.shift
        else {
            historyTriggerKeyCode = nil
            historyModifierFlags = []
            logger.info("History hotkey disabled")
            return
        }
        historyTriggerKeyCode = keyCode
        historyModifierFlags = Self.flags(from: config)
        logger.info("History hotkey set: key=\(config.key)")
    }

    private static func flags(from config: HotkeyConfig) -> CGEventFlags {
        var flags: CGEventFlags = []
        if config.ctrl { flags.insert(.maskControl) }
        if config.meta { flags.insert(.maskCommand) }
        if config.alt { flags.insert(.maskAlternate) }
        if config.shift { flags.insert(.maskShift) }
        if config.fn { flags.insert(.maskSecondaryFn) }
        return flags
    }

    private static let keyCodes: [String: CGKeyCode] = [
        "A": CGKeyCode(kVK_ANSI_A), "B": CGKeyCode(kVK_ANSI_B), "C": CGKeyCode(kVK_ANSI_C),
        "D": CGKeyCode(kVK_ANSI_D), "E": CGKeyCode(kVK_ANSI_E), "F": CGKeyCode(kVK_ANSI_F),
        "G": CGKeyCode(kVK_ANSI_G), "H": CGKeyCode(kVK_ANSI_H), "I": CGKeyCode(kVK_ANSI_I),
        "J": CGKeyCode(kVK_ANSI_J), "K": CGKeyCode(kVK_ANSI_K), "L": CGKeyCode(kVK_ANSI_L),
        "M": CGKeyCode(kVK_ANSI_M), "N": CGKeyCode(kVK_ANSI_N), "O": CGKeyCode(kVK_ANSI_O),
        "P": CGKeyCode(kVK_ANSI_P), "Q": CGKeyCode(kVK_ANSI_Q), "R": CGKeyCode(kVK_ANSI_R),
        "S": CGKeyCode(kVK_ANSI_S), "T": CGKeyCode(kVK_ANSI_T), "U": CGKeyCode(kVK_ANSI_U),
        "V": CGKeyCode(kVK_ANSI_V), "W": CGKeyCode(kVK_ANSI_W), "X": CGKeyCode(kVK_ANSI_X),
        "Y": CGKeyCode(kVK_ANSI_Y), "Z": CGKeyCode(kVK_ANSI_Z),
        "SPACE": CGKeyCode(kVK_Space),
        "F1": CGKeyCode(kVK_F1), "F2": CGKeyCode(kVK_F2), "F3": CGKeyCode(kVK_F3),
        "F4": CGKeyCode(kVK_F4), "F5": CGKeyCode(kVK_F5), "F6": CGKeyCode(kVK_F6),
        "F7": CGKeyCode(kVK_F7), "F8": CGKeyCode(kVK_F8), "F9": CGKeyCode(kVK_F9),
        "F10": CGKeyCode(kVK_F10), "F11": CGKeyCode(kVK_F11), "F12": CGKeyCode(kVK_F12),
    ]

    private func keyCodeForString(_ key: String) -> CGKeyCode? {
        let code = Self.keyCodes[key.uppercased()]
        if code == nil {
            logger.warning("GlobalHotkey: неизвестная клавиша '\(key)' — modifier-only режим")
        }
        return code
    }
}
