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
        case error(message: String)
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
    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "DictationModel")

    // MARK: - Lifecycle tokens

    private var timerTask: Task<Void, Never>?
    private var resetTask: Task<Void, Never>?
    private var hotkeyRetryTask: Task<Void, Never>?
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
        hotkey.applyConfigJSON(prefs.recordingHotkey)
        hotkey.applyHistoryConfigJSON(prefs.historyHotkey)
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
        let appObs = NotificationCenter.default.addObserver(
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
    }

    deinit {
        observers.forEach { NotificationCenter.default.removeObserver($0) }
    }

    // MARK: - Hotkey retry

    /// start() silently does nothing without Accessibility trust, and macOS
    /// grants it only after the user flips a toggle in System Settings —
    /// so keep retrying until the event tap is actually installed.
    private func startHotkeyRetryLoop() {
        guard !GlobalHotkey.shared.isRunning else { return }
        hotkeyRetryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                guard let self else { return }
                let hotkey = GlobalHotkey.shared
                if hotkey.isRunning { return }
                hotkey.start()
                if hotkey.isRunning {
                    self.logger.info("GlobalHotkey started after permission grant")
                    return
                }
            }
        }
    }

    // MARK: - Public API

    func startRecording() async {
        guard state == .idle else { return }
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
        logger.info("startRecording: target=\(self.capturedApp?.displayName ?? "unknown")")

        await MediaPlaybackController.shared.pausePlayingMedia()
        await FeedbackSounds.shared.playStart()

        do {
            try recorder.startRecording()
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
        guard state == .recording else { return }
        stopTimer()
        setState(.transcribing)

        logger.info("stopRecording: transcribing…")
        var didFinishRecording = false

        do {
            let recording = try await Task.detached { [recorder = self.recorder] in
                try recorder.stopRecording()
            }.value

            didFinishRecording = true
            FeedbackSounds.shared.playStop()
            MediaPlaybackController.shared.resumePausedMediaAfterRecording()

            guard let recording else {
                setState(.idle)
                return
            }

            let text = try await TranscriptionService.shared.transcribe(recording: recording)
            lastTranscript = text
            setState(.done(text: text))
            logger.info("transcription done: \(text.prefix(80))")

            saveEntry(text: text, recording: recording)

            // Recording + history run on mic/Input-Monitoring, but posting a
            // synthetic ⌘V needs Accessibility — a separate grant that a rebuild
            // (ad-hoc signature change) silently invalidates. Fail loudly with an
            // actionable message instead of dropping the paste.
            guard TextPaster.isAccessibilityGranted else {
                TextPaster.requestAccessibility()
                logger.error("paste skipped: Accessibility not granted")
                setState(.error(message: String(
                    localized: "Нет доступа к Accessibility — текст сохранён в истории, но не вставлен. Разреши Voca в System Settings → Privacy → Accessibility.",
                    locale: LocalizationManager.shared.locale
                )))
                return
            }

            await TextPaster.paste(
                text: text,
                autoSend: prefs.autoSend,
                into: capturedApp?.runningApp
            )

            // Auto-reset to idle; handle stored so startRecording() can cancel before 2s expire
            resetTask = Task { [weak self] in
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                guard let self, !Task.isCancelled else { return }
                if case .done = self.state { self.setState(.idle) }
            }

        } catch let error as TranscriptionError {
            if !didFinishRecording {
                FeedbackSounds.shared.playStop()
                MediaPlaybackController.shared.resumePausedMediaAfterRecording()
            }
            logger.error("TranscriptionError: \(error.localizedDescription)")
            setState(error == .silentRecording ? .idle : .error(message: error.localizedDescription))
        } catch {
            if !didFinishRecording {
                FeedbackSounds.shared.playStop()
                MediaPlaybackController.shared.resumePausedMediaAfterRecording()
            }
            logger.error("stopRecording error: \(error.localizedDescription)")
            setState(.error(message: error.localizedDescription))
        }
    }

    func dismissError() {
        setState(.idle)
    }

    /// Escape during recording — discard audio, no transcription, no paste.
    func cancelRecording() async {
        guard state == .recording else { return }
        logger.info("cancelRecording: discarding audio")
        stopTimer()
        recorder.forceStop()
        FeedbackSounds.shared.playStop()
        MediaPlaybackController.shared.resumePausedMediaAfterRecording()
        setState(.idle)
    }

    // MARK: - History persistence

    private func saveEntry(text: String, recording: RecordingResult) {
        let entry = TranscriptEntry.create(
            from: text,
            duration: recording.duration,
            mode: prefs.offlineMode ? "offline" : "online",
            language: prefs.recognitionLanguage.rawValue,
            targetApp: capturedApp?.displayName
        )
        let ctx = ModelContext(AppContainer.shared)
        ctx.insert(entry)
        do {
            try ctx.save()
            logger.info("History entry saved: \(entry.wordCount) words")
        } catch {
            logger.error("Failed to save history entry: \(error.localizedDescription)")
        }
    }

    // MARK: - Emergency stop (synchronous — called on app termination)

    func emergencyStop() {
        guard state == .recording || state == .transcribing else { return }
        logger.warning("emergencyStop: forcing mic release")
        recorder.forceStop()
        MediaPlaybackController.shared.resumePausedMediaOnTermination()
        stopTimer()
        GlobalHotkey.shared.escapeArmed = false
        state = .idle
        FlowBarPanel.shared.hide()
    }

    // MARK: - State helpers

    private func setState(_ newState: State) {
        GlobalHotkey.shared.escapeArmed = (newState == .recording)
        withAnimation(.easeOut(duration: VocaTheme.motionStandard)) {
            state = newState
        }
    }

    // MARK: - Timer

    private func startTimer() {
        timerDisplay = "0:00"
        timerTask = Task { [weak self] in
            var seconds = 0
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                seconds += 1
                self?.timerDisplay = "\(seconds / 60):\(String(format: "%02d", seconds % 60))"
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
    var isBusy: Bool { state == .recording || state == .transcribing }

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
        case .error(let msg):
            return String(localized: "Ошибка: \(msg)", locale: locale)
        }
    }
}
