import Foundation
import SwiftUI
import AppKit
import SwiftData
import os

/// Main orchestrator for the dictation flow.
/// State machine: idle → recording → transcribing → done/error.
@MainActor
@Observable
final class DictationModel {
    // MARK: - State

    enum State: Equatable {
        case idle
        case recording
        case transcribing
        case done(text: String)
        /// Вставить было некуда или нельзя, текст оставлен в буфере обмена.
        case copied(text: String)
        case error(message: String)

        /// Имя состояния без содержимого: расшифровка и текст ошибки в журнал
        /// не попадают.
        var logLabel: String {
            switch self {
            case .idle: return "idle"
            case .recording: return "recording"
            case .transcribing: return "transcribing"
            case .done(let text): return "done (\(text.count) chars)"
            case .copied(let text): return "copied (\(text.count) chars)"
            case .error: return "error"
            }
        }
    }

    private(set) var state: State = .idle
    private(set) var lastTranscript: String = ""
    private(set) var timerDisplay: String = "0:00"
    private(set) var rmsLevel: Float = 0
    private(set) var capturedApp: ActiveApp.Info?

    /// Last non-Voca frontmost app — used to paste into the right window when
    /// Voca's own UI has focus at recording start.
    private var lastNonVocaApp: NSRunningApplication?

    // MARK: - Dependencies

    private let recorder = AudioRecorder()
    private let prefs = Preferences.shared
    /// Hard stop for a forgotten hotkey: captured audio and model state grow
    /// with the session, so it must not run unbounded.
    private let maxRecordingSeconds = 20 * 60
    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "DictationModel")

    // MARK: - Lifecycle tokens

    private var timerTask: Task<Void, Never>?
    private var resetTask: Task<Void, Never>?
    private var hotkeyRetryTask: Task<Void, Never>?
    /// True while the current recording is an experimental live-streaming session.
    private var isStreamingSession = false
    /// Set while an async start is in flight, so a stop arriving mid-start
    /// (model still loading) can abort it instead of being ignored.
    private var startInFlight = false
    /// Вставка держит буфер обмена около четверти секунды. Вторая вставка в
    /// это окно сохранила бы как прежнее содержимое расшифровку первой, и
    /// настоящий буфер человека пропал бы.
    private var isDelivering = false
    private var startCancelled = false
    /// Set when the user typed or clicked mid-dictation: live typing stops
    /// editing a field it no longer owns.
    private var typingDetached = false
    /// What the live typer has already inserted into the focused field —
    /// diffed against each new partial so only the delta is typed.
    private var typedText = ""
    private var textTarget: FocusedTextTarget?
    private var inputRevision: UInt64 = 0
    // nonisolated(unsafe): written once in init on MainActor, read only in deinit
    // when no concurrent access is possible. Safe by construction.
    @ObservationIgnored private nonisolated(unsafe) var observers: [NSObjectProtocol] = []

    // MARK: - Init

    init() {
        // Throttled RMS updates — max 30 Hz to avoid main queue saturation
        var lastRMSTime: Double = 0
        recorder.onRMSLevel = { [weak self] rms in
            let now = CACurrentMediaTime()
            guard now - lastRMSTime >= 1.0 / 30 else { return }
            lastRMSTime = now
            DispatchQueue.main.async { self?.rmsLevel = rms }
        }

        let hotkey = GlobalHotkey.shared
        hotkey.onKeyDown = { [weak self] in
            Task { @MainActor in await self?.startRecording() }
        }
        hotkey.onKeyUp = { [weak self] in
            Task { @MainActor in await self?.stopRecording() }
        }
        hotkey.onCancel = { [weak self] in
            Task { @MainActor in await self?.cancelRecording() }
        }
        hotkey.onHistoryToggle = {
            NotificationCenter.default.post(name: .vocaToggleHistory, object: nil)
        }
        hotkey.onPasteLast = { [weak self] in
            Task { @MainActor in await self?.pasteLastTranscript() }
        }
        hotkey.onForeignInput = { [weak self] in
            self?.detachLiveTyping()
        }
        hotkey.applyConfigJSON(prefs.recordingHotkey)
        hotkey.applyHistoryConfigJSON(prefs.historyHotkey)
        hotkey.applyPasteLastConfigJSON(prefs.pasteLastHotkey)
        if !AXIsProcessTrusted() {
            // System prompt registers the app in the Accessibility list —
            // otherwise the user has to add the .app there by hand.
            // Literal key instead of kAXTrustedCheckOptionPrompt: the global
            // var is not concurrency-safe under Swift 6 strict checking.
            let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
            AXIsProcessTrustedWithOptions(options)
        }
        hotkey.start()
        startHotkeyRetryLoop()

        // Track last non-Voca app for correct paste target
        let selfBundle = Bundle.main.bundleIdentifier
        let appObs = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: nil
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier != selfBundle else { return }
            Task { @MainActor [weak self] in self?.lastNonVocaApp = app }
        }

        // Emergency mic cleanup on app quit
        let termObs = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            guard let self else { return }
            MainActor.assumeIsolated { self.emergencyStop() }
        }

        observers = [appObs, termObs]

        FlowBarPanel.shared.configure(dictation: self)
        FlowBarPanel.shared.show()
        StatusItemController.shared.configure(dictation: self)
    }

    deinit {
        observers.forEach {
            NotificationCenter.default.removeObserver($0)
            NSWorkspace.shared.notificationCenter.removeObserver($0)
        }
    }

    // MARK: - Hotkey retry

    /// Какого разрешения не хватает для работы глобальной горячей клавиши.
    /// Интерфейс показывает это вместо молчаливого бездействия: раньше
    /// приложение выглядело работающим, а хоткей не срабатывал.
    enum HotkeyPermissionIssue: Equatable {
        case accessibility
        case inputMonitoring

        var message: String {
            let locale = LocalizationManager.currentLocale
            switch self {
            case .accessibility:
                return String(localized: "Горячая клавиша не работает: нет доступа к Универсальному доступу.", locale: locale)
            case .inputMonitoring:
                return String(localized: "Горячая клавиша не работает: нет доступа к Мониторингу ввода.", locale: locale)
            }
        }

        var settingsURL: URL? {
            switch self {
            case .accessibility:
                return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
            case .inputMonitoring:
                return URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
            }
        }
    }

    private(set) var hotkeyPermissionIssue: HotkeyPermissionIssue?

    /// Причина неработающей горячей клавиши считается по выданным
    /// разрешениям, а не по факту установки перехватчика.
    ///
    /// При выданном Универсальном доступе и невыданном Мониторинге ввода
    /// `CGEvent.tapCreate` возвращает живой перехватчик, который не получит ни
    /// одного события. Опора на `isRunning` в этом случае считала бы, что всё
    /// хорошо, и человек остался бы с молчащей клавишей без объяснений.
    private func refreshHotkeyPermissionIssue() {
        let hotkey = GlobalHotkey.shared
        if !hotkey.accessibilityGranted {
            hotkeyPermissionIssue = .accessibility
        } else if !hotkey.inputMonitoringGranted {
            hotkeyPermissionIssue = .inputMonitoring
        } else {
            hotkeyPermissionIssue = nil
        }
    }

    /// start() silently does nothing without Accessibility trust, and macOS
    /// grants it only after the user flips a toggle in System Settings —
    /// so keep retrying until the event tap is actually installed.
    private func startHotkeyRetryLoop() {
        refreshHotkeyPermissionIssue()
        if hotkeyPermissionIssue == .inputMonitoring {
            // Показывает системный запрос и добавляет приложение в список,
            // иначе человеку пришлось бы искать его там вручную.
            GlobalHotkey.shared.requestInputMonitoring()
        }
        guard hotkeyPermissionIssue != nil || !GlobalHotkey.shared.isRunning else { return }

        hotkeyRetryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self else { return }
                let hotkey = GlobalHotkey.shared
                let hadIssue = self.hotkeyPermissionIssue != nil
                self.refreshHotkeyPermissionIssue()

                if hadIssue, self.hotkeyPermissionIssue == nil, hotkey.isRunning {
                    // Перехватчик, созданный до выдачи Мониторинга ввода,
                    // остаётся живым и молчащим: разрешение проверяется в
                    // момент создания. Без переустановки человек снова
                    // остался бы с мёртвой клавишей, но уже без объяснений.
                    hotkey.stop()
                }
                if !hotkey.isRunning { hotkey.start() }

                if hotkey.isRunning, self.hotkeyPermissionIssue == nil {
                    self.logger.info("GlobalHotkey started after permission grant")
                    return
                }
            }
        }
    }

    // MARK: - Public API

    func startRecording() async {
        // Плашка с результатом или ошибкой держится две секунды и ничего не
        // удерживает, кроме показа. Раньше старт из этих состояний
        // игнорировался: человек отпускал клавиши, сразу жал снова и получал
        // молчание, пока плашка не исчезнет сама.
        switch state {
        case .done, .copied, .error:
            resetTask?.cancel()
            setState(.idle)
        default:
            break
        }

        guard state == .idle, !startInFlight else {
            logger.notice("Start ignored: state \(self.state.logLabel, privacy: .public), start in flight \(self.startInFlight, privacy: .public)")
            return
        }
        startInFlight = true
        startCancelled = false
        GlobalHotkey.shared.escapeArmed = true
        defer {
            startInFlight = false
            GlobalHotkey.shared.escapeArmed = (state == .recording)
        }
        resetTask?.cancel()
        resetTask = nil

        let selfBundle = Bundle.main.bundleIdentifier
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == selfBundle,
           let last = lastNonVocaApp {
            capturedApp = ActiveApp.Info(
                bundleIdentifier: last.bundleIdentifier,
                localizedName: last.localizedName,
                runningApp: last
            )
        } else {
            capturedApp = ActiveApp.capture()
        }
        // Тон играет до открытия микрофона, а не по первому буферу. Сессия
        // захвата открывается около секунды, и сигнал, приходящий через секунду
        // после нажатия, застаёт человека уже говорящим. В запись он при этом
        // не попадает вовсе, поэтому вырезать нечего.
        FeedbackSounds.shared.playStart(enabled: prefs.dictationSoundEffects)
        logger.notice("Dictation start")

        // Оба шага обязаны завершиться до открытия микрофона, иначе музыка и
        // сигнал попадут в запись. Но выполняются они параллельно: пауза
        // музыки идёт через Apple Events и может занять сотни миллисекунд,
        // а последовательное ожидание складывало задержки.
        // Сигнал играет уже после открытия микрофона, см. startBatchRecording:
        // запуск записи обрывает воспроизведение, а ожидание его окончания
        // стоило трети секунды и съедало начала слов.
        textTarget = FocusedTextTarget.capture(in: capturedApp?.runningApp)
        inputRevision = GlobalHotkey.shared.foreignInputRevision
        typingDetached = false
        await MediaPlaybackController.shared.pausePlayingMedia(enabled: prefs.pauseMediaWhileDictating)
        if startCancelled {
            await MediaPlaybackController.shared.resumePausedMedia()
            return
        }

        // Experimental live streaming path: feed the mic to the
        // streaming model and show a growing partial transcript.
        logger.notice(
            """
            Path check: live typing \(self.prefs.liveStreaming, privacy: .public), \
            streaming ready \(StreamingTranscriber.shared.state == .ready, privacy: .public), \
            secure input \(LiveTyper.isSecureInputActive, privacy: .public), \
            model punctuates \(self.prefs.recognitionModel.punctuatesTranscript, privacy: .public)
            """
        )
        // Поток GigaAM уже ставит знаки. Для остальных моделей сохраняется
        // прежний маршрут, где пунктуация могла бы потребовать большой правки.
        let useGigaAM = prefs.recognitionModel == .gigaamV4
        let streaming = StreamingTranscriber.shared
        let liveTypingFits = prefs.liveStreaming && (useGigaAM || !prefs.recognitionModel.punctuatesTranscript)
        let streamingReady = useGigaAM ? streaming.gigaamState == .ready : streaming.state == .ready
        if liveTypingFits, streamingReady {
            // Typing needs Accessibility, same grant as the ⌘V paste path.
            guard TextPaster.isAccessibilityGranted else {
                logger.error("Dictation aborted: Accessibility not granted")
                TextPaster.requestAccessibility()
                await MediaPlaybackController.shared.resumePausedMedia()
                setState(.error(message: String(
                    localized: "Нет доступа к Accessibility — живой ввод недоступен. Разреши Voca в System Settings → Privacy → Accessibility.",
                    locale: LocalizationManager.shared.locale
                )))
                return
            }
            // Secure input (a password field has focus) silently swallows
            // synthetic events, so live typing would type into a void.
            guard !LiveTyper.isSecureInputActive else {
                logger.notice("Secure input active, batch fallback for this dictation")
                return await startBatchRecording()
            }
            typedText = ""
            StreamingTranscriber.shared.onPartial = { [weak self] partial in
                guard let self, self.isStreamingSession, self.state == .recording else { return }
                guard self.canEditLiveTarget else {
                    self.typingDetached = true
                    return
                }
                // Только дописывание. Модель пересматривает сказанное на
                // ходу, и переписывание уже набранного в чужом поле ввода
                // съедало текст. Если новый вариант не продолжает
                // напечатанное, ждём: расхождение уйдёт в уточняющий проход.
                guard partial.hasPrefix(self.typedText) else { return }
                let delta = String(partial.dropFirst(self.typedText.count))
                guard !delta.isEmpty else { return }
                if LiveTyper.insert(delta) { self.typedText = partial } else { self.typingDetached = true }
            }
            do {
                try await streaming.startSession(microphoneUID: prefs.selectedMicrophoneUID, useGigaAM: useGigaAM)
            } catch {
                streaming.onPartial = nil
                logger.error("Live session failed to start: \(error.localizedDescription)")
                await MediaPlaybackController.shared.resumePausedMedia()
                setState(.error(message: error.localizedDescription))
                return
            }
            if startCancelled {
                logger.notice("Start aborted: released while model was loading")
                StreamingTranscriber.shared.cancelSession()
                StreamingTranscriber.shared.onPartial = nil
                MediaPlaybackController.shared.resumePausedMediaAfterRecording()
                setState(.idle)
                return
            }
            isStreamingSession = true
            setState(.recording)
            startTimer()
            return
        }

        if liveTypingFits {
            // Streaming model not ready — record the normal way this once so
            // the key press is instant. prepare() only loads a model already
            // on disk; a missing one waits for the download in settings.
            logger.info("live streaming not ready — batch fallback for this dictation")
            Task {
                if useGigaAM { await streaming.prepareGigaAM() } else { await streaming.prepare() }
            }
        }

        await startBatchRecording()
    }

    /// The classic path: record to a file, transcribe and paste on release.
    /// Also the fallback whenever live streaming can't run for one dictation.
    private func startBatchRecording() async {
        do {
            try await recorder.startRecording(microphoneUID: prefs.selectedMicrophoneUID)
            if startCancelled {
                _ = try? await recorder.stopRecording()
                await MediaPlaybackController.shared.resumePausedMedia()
                setState(.idle)
                return
            }
        } catch {
            logger.error("startRecording failed: \(error.localizedDescription)")
            await MediaPlaybackController.shared.resumePausedMedia()
            setState(.error(message: error.localizedDescription))
            return
        }

        setState(.recording)
        startTimer()
    }

    func stopRecording() async {
        guard state == .recording else {
            // Released before the model finished loading — tell the pending
            // start to abort instead of dropping into an endless recording.
            if startInFlight { startCancelled = true }
            return
        }
        if isStreamingSession {
            await finishStreamingSession()
            return
        }
        stopTimer()
        setState(.transcribing)

        logger.notice("Recording stopped, transcribing")
        var didFinishRecording = false

        do {
            let recording = try await recorder.stopRecording()

            didFinishRecording = true
            FeedbackSounds.shared.playStop(enabled: prefs.dictationSoundEffects)
            MediaPlaybackController.shared.resumePausedMediaAfterRecording()

            guard let recording else {
                setState(.idle)
                return
            }

            let text = try await TranscriptionService.shared.transcribe(
                recording: recording,
                model: prefs.recognitionModel,
                language: prefs.recognitionLanguage,
                terms: prefs.dictationTerms)
            lastTranscript = text
            setState(.done(text: text))
            logger.notice("Transcription done: \(text.count) characters")

            let destination = Self.pasteDestination(fallback: capturedApp?.runningApp)
            saveEntry(text: text, duration: recording.duration, targetApp: destination?.localizedName)

            await deliver(text, into: destination, autoSend: true)


        } catch let error as TranscriptionError {
            if !didFinishRecording {
                FeedbackSounds.shared.playStop(enabled: prefs.dictationSoundEffects)
                MediaPlaybackController.shared.resumePausedMediaAfterRecording()
            }
            logger.error("TranscriptionError: \(error.localizedDescription)")
            setState(error == .silentRecording ? .idle : .error(message: error.localizedDescription))
        } catch {
            if !didFinishRecording {
                FeedbackSounds.shared.playStop(enabled: prefs.dictationSoundEffects)
                MediaPlaybackController.shared.resumePausedMediaAfterRecording()
            }
            logger.error("stopRecording error: \(error.localizedDescription)")
            setState(.error(message: error.localizedDescription))
        }
    }

    /// Завершает живой ввод. Пакетный проход уточняет Nemotron или
    /// восстанавливает запись после сбоя GigaAM.
    private func finishStreamingSession() async {
        stopTimer()
        setState(.transcribing)
        defer { isStreamingSession = false; textTarget = nil; typedText = "" }

        let (streamingText, samples, usedGigaAM, gigaamFailed) = await StreamingTranscriber.shared.finishSession()
        StreamingTranscriber.shared.onPartial = nil
        FeedbackSounds.shared.playStop(enabled: prefs.dictationSoundEffects)
        MediaPlaybackController.shared.resumePausedMediaAfterRecording()

        // Тон старта уже вырезан из захвата по своей позиции, поэтому здесь
        // длительность полезная целиком и обрезать в распознавании нечего.
        let duration = Double(samples.count) / Double(StreamingTranscriber.sampleRate)
        // Записи короче полусекунды полезной части модель разбирает как шум и
        // выдумывает текст: человек молчал, а в поле появлялись слова.
        guard !samples.isEmpty else {
            // Пустой захват это отказ оборудования, а не короткая запись, и
            // молчать о нём нельзя: человек говорил, а в поле ничего не пришло.
            logger.error("Live capture produced no audio")
            setState(.error(message: String(
                localized: "Микрофон не передал звук. Проверьте устройство ввода в настройках звука и попробуйте ещё раз.",
                locale: LocalizationManager.currentLocale
            )))
            return
        }
        guard usedGigaAM || duration >= 0.5 else {
            logger.notice("Recording too short (\(duration, format: .fixed(precision: 2))s), discarded")
            setState(.idle)
            return
        }
        // Тишину пакетная модель разбирает как речь и выдумывает целые фразы:
        // человек нажимал клавишу и молчал, а в поле появлялось «Вот и все».
        // Отбрасывается только запись, на которой молчат оба независимых
        // признака: потоковая модель ничего не выдала и энергии речи нет.
        let detector = SpeechDetector()
        detector.feed(samples: samples, sampleRate: StreamingTranscriber.sampleRate)
        if streamingText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, !detector.hasSpeech {
            logger.notice("No speech in \(duration, format: .fixed(precision: 2))s of capture, discarded")
            setState(.idle)
            return
        }
        var corrected = streamingText
        var needsGigaAMRecovery = gigaamFailed
        // Nemotron пропускает уточнение при отказе пакетной модели. После сбоя
        // GigaAM повторяем запись через v4: состояние распознавателя могло
        // относиться к другой модели, а загрузка весов здесь не разрешена.
        let batchModelUsable: Bool
        if case .failed = SpeechRecognizer.shared.state { batchModelUsable = false } else { batchModelUsable = true }
        if needsGigaAMRecovery || (!usedGigaAM && batchModelUsable) {
            let wav = RecordingResult.wavData(from: samples)
            let recording = RecordingResult(
                audioData: wav,
                duration: duration,
                hasSpeech: true,
                leadingTrimSeconds: 0
            )
            do {
                let batch = try await TranscriptionService.shared.transcribe(
                    recording: recording,
                    model: usedGigaAM ? .gigaamV4 : prefs.recognitionModel,
                    language: prefs.recognitionLanguage,
                    terms: prefs.dictationTerms)
                if !batch.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    corrected = batch
                    needsGigaAMRecovery = false
                }
            } catch {
                // Not fatal — the streaming text stands in, but a correction
                // pass that always fails must not fail silently.
                logger.error("batch correction failed: \(error.localizedDescription)")
            }
        }

        let text = corrected.trimmingCharacters(in: .whitespacesAndNewlines)
        if needsGigaAMRecovery {
            if !text.isEmpty {
                lastTranscript = text
                saveEntry(text: text, duration: duration)
            }
            let message = text.isEmpty
                ? String(localized: "Сбой живого ввода. Не удалось распознать запись.", locale: LocalizationManager.currentLocale)
                : String(localized: "Сбой живого ввода. В истории сохранена только часть записи.", locale: LocalizationManager.currentLocale)
            setState(.error(message: message))
            return
        }
        if !canEditLiveTarget {
            // The user edited the field mid-dictation; touching it now would
            // delete their work, so the transcript only goes to history.
            logger.notice("Live typing detached, field left untouched")
            typedText = ""
            guard !text.isEmpty else { setState(.idle); return }
            lastTranscript = text
            saveEntry(text: text, duration: duration)
            leaveForManualPaste(text)
            return
        }

        // Переписывание уже напечатанного ограничено по объёму правки.
        //
        // Уточняющий проход даёт более точный текст, но правит его в чужом
        // поле ввода, вычисляя разницу и двигая курсор. Когда правка большая,
        // эта арифметика промахивается: наблюдалось стирание и перескоки
        // текста. Если исправлять надо больше трети напечатанного, поле
        // остаётся как есть, а точный вариант уходит в историю.
        let typedCount = typedText.count
        let editSize = LiveTyper.editDistanceBudget(previous: typedText, to: text)
        let editIsSmall = typedCount == 0 || Double(editSize) / Double(typedCount) <= 0.34
        if usedGigaAM {
            if text.hasPrefix(typedText) {
                let tail = String(text.dropFirst(typedText.count))
                if !tail.isEmpty, LiveTyper.insert(tail) { typedText = text }
            }
            if typedText != text, !text.isEmpty {
                lastTranscript = text
                saveEntry(text: text, duration: duration)
                leaveForManualPaste(text)
                return
            }
        } else if editIsSmall, typedText.isEmpty || textTarget?.ownsInsertedText(typedText) == true {
            typedText = LiveTyper.reconcile(previous: typedText, to: text)
        } else {
            // Стирание напечатанного целиком здесь пробовали: на живой
            // диктовке в Claude оно съело текст левее вставки. Владение полем
            // проверено, но число напечатанных символов и число нажатий
            // Backspace в чужом поле совпадают не всегда: Chromium свои
            // правки (перенос строки, автозамену) в наш счётчик не приносит.
            // Поле остаётся как напечаталось, точный текст уходит в историю.
            logger.notice("Correction too large (\(editSize) of \(typedCount)), field left as typed")
        }
        guard !text.isEmpty else { setState(.idle); return }

        if prefs.autoSend, typedText == text {
            try? await Task.sleep(for: .milliseconds(80))
            if canEditLiveTarget, textTarget?.ownsInsertedText(text) == true { LiveTyper.sendReturn() }
        }

        lastTranscript = text
        setState(.done(text: text))
        saveEntry(text: text, duration: duration)
    }

    /// Вставляет расшифровку в поле, которое в фокусе сейчас, а не в то, что
    /// было при старте: человек мог кликнуть в нужное поле уже во время
    /// записи, и так же ведут себя Wispr Flow, VoiceInk и Handy. Если вставить
    /// некуда или нельзя, текст остаётся в буфере для ручной вставки, потому
    /// что расшифровка цела, и красная ошибка здесь вводила бы в заблуждение.
    /// `autoSend` разрешает Enter только для обычной диктовки и только если
    /// адресат тот же, что при старте: человек мог начать сообщение в Slack, а
    /// отпустить клавишу в терминале, и Enter выполнил бы текст как команду.
    private func deliver(_ text: String, into app: NSRunningApplication?, autoSend: Bool) async {
        isDelivering = true
        defer { isDelivering = false }
        // Синтетический ⌘V требует Универсального доступа, который пересборка
        // с другой подписью молча сбрасывает: системный запрос напоминает о нём.
        guard TextPaster.isAccessibilityGranted else {
            TextPaster.requestAccessibility()
            logger.notice("Paste skipped: Accessibility not granted, text left in the clipboard")
            leaveForManualPaste(text)
            return
        }
        guard let target = FocusedTextTarget.capture(in: app), target.acceptsText else {
            logger.notice("Paste skipped: no focused text field, text left in the clipboard")
            leaveForManualPaste(text)
            return
        }
        do {
            try await TextPaster.paste(
                text: text,
                autoSend: autoSend && prefs.autoSend && sameAppAsAtStart(app),
                into: app,
                target: target
            )
        } catch TextPaster.PasteFailure.secureInputActive {
            guard !isBusy else { return }
            setState(.copied(text: text))
        } catch TextPaster.PasteFailure.targetUnavailable {
            logger.notice("Paste did not land, text left in the clipboard")
            // Активация цели отдаёт главный актор до 600 мс, и за это время
            // могла начаться новая запись: её состояние не затирается.
            guard !isBusy else { return }
            leaveForManualPaste(text)
        } catch {
            logger.error("paste failed: \(error.localizedDescription)")
            guard !isBusy else { return }
            setState(.error(message: error.localizedDescription))
        }
    }

    /// Вставляет последнюю расшифровку из истории ещё раз в поле, которое
    /// сейчас в фокусе. Текст берётся из истории, а не из памяти, чтобы
    /// удалённая человеком запись не вставлялась снова.
    func pasteLastTranscript() async {
        guard !isBusy else { return }
        guard !isDelivering else {
            logger.notice("Paste last ignored: a paste is in flight")
            return
        }
        guard let text = Self.latestHistoryText(), !text.isEmpty else {
            logger.notice("Paste last: history is empty")
            return
        }
        await deliver(text, into: Self.pasteDestination(fallback: capturedApp?.runningApp), autoSend: false)
    }

    private func sameAppAsAtStart(_ app: NSRunningApplication?) -> Bool {
        let same = app?.processIdentifier == capturedApp?.runningApp?.processIdentifier
        if !same { logger.notice("Auto-send skipped: the target app changed during recording") }
        return same
    }

    private static func latestHistoryText() -> String? {
        var descriptor = FetchDescriptor<TranscriptEntry>(sortBy: [SortDescriptor(\.createdAt, order: .reverse)])
        descriptor.fetchLimit = 1
        return (try? AppContainer.shared.mainContext.fetch(descriptor))?.first?.transcript
    }

    /// Активное приложение, а если на переднем плане сама Voca (человек нажал
    /// кнопку на флоу-баре или в меню), то приложение, бывшее активным при старте.
    private static func pasteDestination(fallback: NSRunningApplication?) -> NSRunningApplication? {
        let frontmost = NSWorkspace.shared.frontmostApplication
        if frontmost?.processIdentifier == ProcessInfo.processInfo.processIdentifier { return fallback }
        return frontmost ?? fallback
    }

    private func leaveForManualPaste(_ text: String) {
        if TextPaster.copyForManualPaste(text) {
            setState(.copied(text: text))
        } else {
            setState(.error(message: TextPaster.PasteFailure.clipboardWriteFailed.localizedDescription))
        }
    }

    func dismissError() {
        guard case .error = state else { return }
        setState(.idle)
    }

    /// Stop editing the field once the user has taken it over: further
    /// partials are dropped and the final text only goes to history.
    private var canEditLiveTarget: Bool {
        guard !typingDetached,
              inputRevision == GlobalHotkey.shared.foreignInputRevision,
              !LiveTyper.isSecureInputActive,
              let textTarget else { return false }
        return typedText.isEmpty ? textTarget.hasOriginalSelection : textTarget.ownsInsertedText(typedText)
    }

    private func detachLiveTyping() {
        guard (isStreamingSession || startInFlight), !typingDetached else { return }
        typingDetached = true
        logger.notice("Live typing detached: the person took the field over")
    }

    /// Возвращает в исходное состояние через паузу, достаточную, чтобы человек
    /// увидел результат или текст ошибки.
    ///
    /// Отказы вроде неудачной вставки штатны: расшифровка при них сохранена в
    /// истории, и работа продолжается. Пока возврат planировался только из
    /// `.done`, приложение застревало в `.error` навсегда, потому что запуск
    /// диктовки требует `.idle`, и после первого же отказа горячая клавиша
    /// молчала до перезапуска.
    private func scheduleIdleReset() {
        resetTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: Self.idleResetDelay)
            guard let self, !Task.isCancelled else { return }
            switch self.state {
            case .done, .copied, .error: self.setState(.idle)
            default: break
            }
        }
    }

    /// Сколько результат и текст ошибки держатся на экране до возврата в
    /// исходное состояние.
    private static let idleResetDelay: UInt64 = 2_000_000_000

    /// Escape during recording — discard audio, no transcription, no paste.
    func cancelRecording() async {
        if startInFlight { startCancelled = true; return }
        guard state == .recording else { return }
        logger.notice("Dictation cancelled")
        logger.notice("Recording discarded")
        stopTimer()
        if isStreamingSession {
            isStreamingSession = false
            StreamingTranscriber.shared.cancelSession()
            StreamingTranscriber.shared.onPartial = nil
            // Escape discards the dictation — remove what was typed live.
            if canEditLiveTarget, textTarget?.ownsInsertedText(typedText) == true {
                LiveTyper.deleteBackward(typedText.count)
            }
            typedText = ""
        } else {
            recorder.forceStop()
        }
        FeedbackSounds.shared.playStop(enabled: prefs.dictationSoundEffects)
        MediaPlaybackController.shared.resumePausedMediaAfterRecording()
        setState(.idle)
    }

    // MARK: - History persistence

    private func saveEntry(text: String, duration: TimeInterval, targetApp: String? = nil) {
        let entry = TranscriptEntry.create(
            from: text,
            duration: duration,
            language: prefs.recognitionLanguage.rawValue,
            targetApp: targetApp ?? capturedApp?.displayName
        )
        let ctx = ModelContext(AppContainer.shared)
        ctx.insert(entry)
        do {
            try ctx.save()
            AppContainer.restrictStoreFiles()
            logger.notice("History entry saved: \(entry.wordCount) words")
        } catch {
            logger.error("Failed to save history entry: \(error.localizedDescription)")
        }
    }

    // MARK: - Emergency stop (synchronous — called on app termination)

    func emergencyStop() {
        guard startInFlight || state == .recording || state == .transcribing else { return }
        startCancelled = true
        logger.warning("emergencyStop: forcing mic release")
        if isStreamingSession {
            isStreamingSession = false
            StreamingTranscriber.shared.cancelSession()
        }
        recorder.forceStop()
        MediaPlaybackController.shared.resumePausedMediaOnTermination()
        stopTimer()
        GlobalHotkey.shared.escapeArmed = false
        state = .idle
        FlowBarPanel.shared.hide()
    }

    // MARK: - State helpers

    private func setState(_ newState: State) {
        // В журнал идёт только имя состояния. Полное описание печатало бы
        // содержимое done(text:), то есть расшифровку речи, в системный
        // журнал, откуда её не удалить. См. docs/security-data-map.md.
        logger.notice("State -> \(newState.logLabel, privacy: .public)")
        GlobalHotkey.shared.escapeArmed = (newState == .recording)
        withAnimation(.easeOut(duration: VocaTheme.motionStandard)) {
            state = newState
        }

        // Возврат планируется здесь, а не в каждой ветке отдельно: путей,
        // заканчивающихся ошибкой, семь, и достаточно забыть один, чтобы
        // приложение снова застряло.
        switch newState {
        case .done, .copied, .error: scheduleIdleReset()
        default: break
        }
    }

    // MARK: - Timer

    private func startTimer() {
        // Cancel first: an orphaned task from a previous session would keep
        // its own counter and fight this one for timerDisplay (jumping timer).
        timerTask?.cancel()
        timerDisplay = "0:00"
        timerTask = Task { [weak self] in
            var seconds = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                guard !Task.isCancelled else { return }
                seconds += 1
                guard let self else { return }
                self.timerDisplay = "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
                if seconds >= self.maxRecordingSeconds {
                    self.logger.warning("recording hit the cap — stopping")
                    await self.stopRecording()
                    return
                }
            }
        }
    }

    private func stopTimer() {
        timerTask?.cancel()
        timerTask = nil
        timerDisplay = "0:00"
    }

    // MARK: - Computed

    var isRecording: Bool { state == .recording }
    var isTranscribing: Bool { state == .transcribing }
    var isBusy: Bool { startInFlight || state == .recording || state == .transcribing }

    var statusText: String {
        let locale = LocalizationManager.shared.locale
        switch state {
        case .idle:
            return String(localized: "Готов к записи", locale: locale)
        case .recording:
            return String(localized: "Запись \(timerDisplay)", locale: locale)
        case .transcribing:
            return String(localized: "Распознаю…", locale: locale)
        case .done:
            return String(localized: "Готово", locale: locale)
        case .copied:
            return String(localized: "Скопировано, вставьте ⌘V", locale: locale)
        case .error(let msg):
            return String(localized: "Ошибка: \(msg)", locale: locale)
        }
    }
}
