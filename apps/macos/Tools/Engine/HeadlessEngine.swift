// Долгоживущий процесс движка: команды и события построчно в stdin и stdout.
//
// Модель остаётся в памяти между диктовками, микрофон открывается только на
// время `start` и закрывается на `stop`, `cancel` и `quit`. Состояние живёт на
// главном акторе: команды приходят по одной, и параллельных записей не
// возникает по построению.

import AudioCommon
import Foundation

@MainActor
final class HeadlessEngine {
    private enum State: String {
        case idle
        case loading
        case recording
        case transcribing
    }

    private let options: EngineOptions
    private let recorder = AudioRecorder()
    private var state: State = .idle
    private var idleTask: Task<Void, Never>?
    private var signalSources: [DispatchSourceSignal] = []
    private var isShuttingDown = false
    private var lastLevelAt: CFAbsoluteTime = 0

    init(options: EngineOptions) {
        self.options = options
        recorder.onRMSLevel = { [weak self] rms in
            // AudioRecorder зовёт колбэк из Task { @MainActor }, поэтому
            // состояние движка доступно без лишнего переключения.
            MainActor.assumeIsolated {
                self?.emitLevel(rms)
            }
        }
    }

    // MARK: - Запуск

    func run() async {
        installSignalHandlers()
        ModelIntegrity.manifestsDirectory = options.resolvedManifests()
        writeJSON([
            "event": "ready",
            "version": engineVersion(),
            "model": options.model.cliName,
            "manifests": options.resolvedManifests().path,
            "idleUnloadSeconds": options.idleUnloadSeconds,
        ])
        await readCommands()
    }

    private func readCommands() async {
        let lines = AsyncStream<String> { continuation in
            // readLine блокирует поток, поэтому читаем вне главного актора.
            // Один читатель на процесс: смешивать FileHandle и readLine нельзя,
            // буферы съедят друг друга.
            DispatchQueue.global(qos: .userInitiated).async {
                while let line = readLine(strippingNewline: true) {
                    continuation.yield(line)
                }
                continuation.finish()
            }
        }
        for await line in lines {
            await handle(line: line)
            if isShuttingDown { return }
        }
        // Конец stdin означает, что вызывающий процесс закрыл трубу: держать
        // микрофон и модель после этого незачем.
        await shutdown(exitCode: 0)
    }

    private func handle(line: String) async {
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let data = trimmed.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let command = object["cmd"] as? String else {
            writeJSONError("invalid_command", "ожидался объект {\"cmd\": ...}")
            return
        }

        switch command {
        case "start":
            await start()
        case "stop":
            await stop()
        case "cancel":
            await cancel()
        case "status":
            emitStatus()
        case "transcribe":
            guard let path = object["path"] as? String else {
                writeJSONError("invalid_command", "после transcribe нужен path")
                return
            }
            await transcribe(path: path)
        case "quit":
            await shutdown(exitCode: 0)
        default:
            // Процесс продолжает работать: неизвестную команду отправил
            // клиент, и ронять из-за неё сессию человеку незачем.
            writeJSONError("unknown_command", "неизвестная команда \(command)")
        }
    }

    // MARK: - Команды

    private func start() async {
        guard state == .idle else {
            reportBusy(command: "start")
            return
        }
        idleTask?.cancel()
        idleTask = nil
        state = .loading
        emitState()

        if SpeechRecognizer.shared.loadedModel != options.model {
            do {
                try await SpeechRecognizer.shared.load(options.model)
            } catch {
                state = .idle
                emitState()
                emitFailure(EngineFailure.from(error, model: options.model))
                scheduleIdleUnload()
                return
            }
        }
        guard !isShuttingDown else { return }

        do {
            // Микрофон не выбирается настройкой: движок не читает Preferences,
            // поэтому действует то же автоматическое правило, что у человека
            // по умолчанию.
            try await recorder.startRecording(microphoneUID: nil, opensSettingsOnDenial: false)
        } catch MicCapture.CaptureError.permissionDenied {
            state = .idle
            emitState()
            emitPermissionDenied()
            scheduleIdleUnload()
            return
        } catch {
            state = .idle
            emitState()
            writeJSONError("microphone_unavailable", error.localizedDescription)
            scheduleIdleUnload()
            return
        }

        lastLevelAt = 0
        state = .recording
        emitState()
    }

    private func stop() async {
        guard state == .recording else {
            reportNotRecording(command: "stop")
            return
        }
        state = .transcribing
        emitState()

        let recording: RecordingResult?
        do {
            recording = try await recorder.stopRecording()
        } catch {
            state = .idle
            emitState()
            writeJSONError("capture_failed", error.localizedDescription)
            scheduleIdleUnload()
            return
        }

        // Короткое нажатие и запись без голоса это не отказ, а пустой
        // результат: вызывающий процесс вставляет тогда пустую строку и не
        // показывает ошибку человеку.
        guard let recording, recording.hasSpeech else {
            emitText("", empty: true, durationMs: nil)
            state = .idle
            emitState()
            scheduleIdleUnload()
            return
        }

        let started = CFAbsoluteTimeGetCurrent()
        do {
            let text = try await TranscriptionService.shared.transcribe(
                recording: recording,
                model: options.model,
                language: options.language,
                terms: "")
            emitText(text, empty: false, durationMs: Int((CFAbsoluteTimeGetCurrent() - started) * 1000))
        } catch let error as TranscriptionError where error == .silentRecording {
            emitText("", empty: true, durationMs: nil)
        } catch {
            emitFailure(EngineFailure.from(error, model: options.model))
        }

        state = .idle
        emitState()
        scheduleIdleUnload()
    }

    private func cancel() async {
        guard state == .recording else {
            reportNotRecording(command: "cancel")
            return
        }
        await recorder.cancelRecording()
        state = .idle
        emitState()
        scheduleIdleUnload()
    }

    private func transcribe(path: String) async {
        guard state == .idle else {
            reportBusy(command: "transcribe")
            return
        }
        // Файл проверяется до загрузки модели: опечатка в пути не должна
        // стоить секунд загрузки, а при отсутствующей модели спека ждёт
        // именно file_not_found.
        guard FileManager.default.fileExists(atPath: path) else {
            writeJSONError("file_not_found", "файл не найден: \(path)")
            return
        }
        idleTask?.cancel()
        idleTask = nil

        if SpeechRecognizer.shared.loadedModel != options.model {
            state = .loading
            emitState()
            do {
                try await SpeechRecognizer.shared.load(options.model)
            } catch {
                state = .idle
                emitState()
                emitFailure(EngineFailure.from(error, model: options.model))
                scheduleIdleUnload()
                return
            }
        }

        state = .transcribing
        emitState()
        do {
            let result = try await FileTranscriber.transcribe(
                file: URL(fileURLWithPath: path),
                model: options.model,
                language: options.language)
            emitText(result.text, empty: result.empty, durationMs: result.durationMs)
        } catch let failure as EngineFailure {
            // Файла нет или модель не сошлась: сессия продолжается, клиент
            // получает код и сам решает, что показать человеку.
            emitFailure(failure)
        } catch {
            emitFailure(EngineFailure.from(error, model: options.model))
        }
        state = .idle
        emitState()
        scheduleIdleUnload()
    }

    private func emitStatus() {
        let manifests = options.resolvedManifests()
        ModelIntegrity.manifestsDirectory = manifests
        let models = RecognitionModel.allCases.map { model in
            ["model": model.cliName, "installed": SpeechRecognizer.shared.isInstalled(model)]
        }
        writeJSON([
            "event": "status",
            "version": engineVersion(),
            "manifests": manifests.path,
            "models": models,
            "model": options.model.cliName,
            "loaded": SpeechRecognizer.shared.loadedModel?.cliName ?? NSNull(),
            "state": state.rawValue,
        ])
    }

    // MARK: - Простой

    /// Выгружает модель после простоя. Таймер сбрасывается каждой командой,
    /// поэтому вторая диктовка после паузы начинается с `loading`.
    private func scheduleIdleUnload() {
        idleTask?.cancel()
        idleTask = nil
        guard options.idleUnloadSeconds > 0,
              SpeechRecognizer.shared.loadedModel != nil,
              state == .idle else { return }

        let seconds = options.idleUnloadSeconds
        idleTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard let self, !Task.isCancelled, self.state == .idle else { return }
            await SpeechRecognizer.shared.unload()
            self.idleTask = nil
        }
    }

    // MARK: - Завершение

    private func installSignalHandlers() {
        for number in [SIGTERM, SIGINT] {
            signal(number, SIG_IGN)
            let source = DispatchSource.makeSignalSource(signal: number, queue: .global(qos: .userInitiated))
            // @Sendable обязателен: без него замыкание наследует изоляцию
            // главного актора, а libdispatch зовёт его на своей очереди, и
            // проверка исполнителя роняет процесс трапом вместо завершения.
            source.setEventHandler { @Sendable [weak self] in
                Task { @MainActor in
                    await self?.shutdown(exitCode: 0)
                }
            }
            source.resume()
            signalSources.append(source)
        }
    }

    private func shutdown(exitCode: Int32) async {
        guard !isShuttingDown else { return }
        isShuttingDown = true
        idleTask?.cancel()
        idleTask = nil

        // Микрофон закрывается до выхода: иначе захват переживёт процесс на
        // долю секунды, и приложение не сможет открыть устройство.
        if state == .recording {
            await recorder.cancelRecording()
        } else {
            recorder.forceStop()
        }
        state = .idle
        await SpeechRecognizer.shared.unload()
        exit(exitCode)
    }

    // MARK: - События

    private func emitState() {
        writeJSON(["event": "state", "value": state.rawValue])
    }

    private func emitLevel(_ rms: Float) {
        // Колбэк может прийти уже после остановки: индикатору нужны значения
        // только во время записи.
        guard state == .recording else { return }
        let now = CFAbsoluteTimeGetCurrent()
        // Индикатору хватает десяти обновлений в секунду: чаще перерисовка
        // терминала только жжёт процессор.
        guard now - lastLevelAt >= 0.1 else { return }
        lastLevelAt = now
        writeJSON(["event": "level", "value": min(max(rms, 0), 1)])
    }

    private func emitText(_ text: String, empty: Bool, durationMs: Int?) {
        var payload: [String: Any] = [
            "event": "text",
            "value": text,
            "empty": empty,
            "model": options.model.cliName,
        ]
        if let durationMs { payload["durationMs"] = durationMs }
        writeJSON(payload)
    }

    private func emitFailure(_ failure: EngineFailure) {
        writeJSONError(failure.code, failure.message)
    }

    private func emitPermissionDenied() {
        writeJSONError(
            "permission_denied",
            "Нет доступа к микрофону. Разрешение выдаёт приложение, из которого запущен движок: \(ResponsibleApplication.localizedName). Включите его в «Системные настройки» → «Конфиденциальность и безопасность» → «Микрофон».")
    }

    private func reportBusy(command: String) {
        writeJSONError("busy", "команда \(command) не выполнена: движок занят (\(state.rawValue))")
    }

    private func reportNotRecording(command: String) {
        writeJSONError("not_recording", "команда \(command) не выполнена: запись не идёт")
    }
}
