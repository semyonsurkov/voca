import AVFoundation
import AppKit
import os

/// Владеет захватом микрофона: сессией, выбором устройства и приведением
/// буферов к частоте, которую ждут модели.
///
/// Через `AVCaptureSession`, а не `AVAudioEngine`. У движка узлы входа и выхода
/// делят один `AUAudioUnit`, поэтому назначить ему конкретный микрофон нельзя:
/// назначение либо игнорируется, либо утягивает за собой выход. У сессии
/// устройство задаётся идентификатором, и системное по умолчанию в выборе не
/// участвует. Это и решает главную проблему: пока приложение не открывает
/// микрофон Bluetooth-гарнитуры, наушники остаются в стереорежиме, а не
/// переходят в гарнитурный, где звук моно, полоса узкая и первая секунда
/// записи теряется на переключении.
///
/// `@unchecked Sendable`: состояние сессии живёт на управляющей очереди, а
/// разбор буферов идёт на своей и закрыт замком.
final class MicCapture: NSObject, @unchecked Sendable {
    /// Что происходило с захватом за сессию. Возвращается на остановке, чтобы
    /// тишина в записи объяснялась журналом, а не догадками.
    struct Diagnostics {
        var buffers = 0
        var restarts = 0
        var droppedBuffers = 0
        /// Пришёл ли хоть один ненулевой сэмпл. Отличает молчащее устройство от
        /// молчащего человека.
        var sawSignal = false
        var lastError: String?
    }

    private let targetSampleRate: Int
    /// Выбранный в настройках микрофон, `nil` для автоматического выбора.
    private let microphoneUID: String?
    /// Открывать ли раздел настроек при отказе. Приложению это помогает найти
    /// переключатель, движку нет: он живёт в чужом процессе и повторяет
    /// команду `start`, а открытые окна настроек на каждый повтор мешают.
    private let opensSettingsOnDenial: Bool
    private let onSamples: @Sendable ([Float]) -> Void

    private let controlQueue = DispatchQueue(label: "com.semyonsurkov.voca.mic-capture")
    private let sampleQueue = DispatchQueue(label: "com.semyonsurkov.voca.mic-samples")
    private let statsLock = NSLock()
    private let logger = Logger(subsystem: "com.semyonsurkov.voca", category: "MicCapture")
    /// Потолок перезапусков за сессию: устройство, отваливающееся раз за разом,
    /// иначе крутит перезапуск бесконечно.
    private static let maxRestarts = 3
    private static let builtInDeviceUID = "BuiltInMicrophoneDevice"
    /// Сколько первых буферов проверяется на полную тишину, прежде чем
    /// отказаться от выбранного устройства. Тридцать буферов это около четверти
    /// секунды.
    private static let silenceProbeBuffers = 30

    /// Доступ только с `controlQueue`.
    private var session: AVCaptureSession?
    private var errorObserver: NSObjectProtocol?
    private var active = false
    private var restartsDone = 0
    /// Выбрано ли устройство вместо системного по умолчанию и отказались ли от
    /// него уже из-за тишины.
    private var overrodeDevice = false
    private var silenceFallbackDone = false
    /// Доступ только с `sampleQueue`.
    private var loggedFormat = false
    /// Пересоздаётся при смене формата устройства между сессиями.
    private var resampler: MicResampler?
    private var resamplerFormat: AVAudioFormat?
    /// Доступ только под `statsLock`.
    private var stats = Diagnostics()

    init(
        targetSampleRate: Int,
        microphoneUID: String?,
        opensSettingsOnDenial: Bool = true,
        onSamples: @escaping @Sendable ([Float]) -> Void
    ) {
        self.targetSampleRate = targetSampleRate
        self.microphoneUID = microphoneUID
        self.opensSettingsOnDenial = opensSettingsOnDenial
        self.onSamples = onSamples
    }

    func start() async throws {
        try await ensureMicrophoneAccess()
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            controlQueue.async {
                self.statsLock.lock()
                self.stats = Diagnostics()
                self.statsLock.unlock()

                self.sampleQueue.sync {
                    self.loggedFormat = false
                    self.resampler = nil
                    self.resamplerFormat = nil
                }

                self.active = true
                self.restartsDone = 0
                self.overrodeDevice = false
                self.silenceFallbackDone = false

                do {
                    try self.buildAndStartSession()
                    continuation.resume()
                } catch {
                    // Неудачный старт закрывает сессию целиком, иначе наблюдатель
                    // переживёт его и будет поднимать микрофон впустую.
                    self.teardown()
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// Останавливает захват и возвращает счётчики. Разбор идёт на своей очереди
    /// и главный поток не держит.
    func stop() -> Diagnostics {
        controlQueue.async {
            guard self.active else { return }
            self.teardown()
            self.logger.notice("Mic capture stopped")
        }

        statsLock.lock()
        let result = stats
        statsLock.unlock()
        return result
    }

    func stopAndDrain() async -> Diagnostics {
        await withCheckedContinuation { continuation in
            controlQueue.async {
                self.teardown()
                self.sampleQueue.async {
                    let result = self.statsLock.withLock { self.stats }
                    continuation.resume(returning: result)
                }
            }
        }
    }

    /// Спрашивает доступ к микрофону и дожидается ответа.
    ///
    /// Без разрешения macOS не отказывает в захвате, а отдаёт буферы,
    /// заполненные нулями: сессия выглядит исправной, длительность и число
    /// кадров правильные, а записи нет. Молчаливая тишина стоила нескольких
    /// вечеров, поэтому здесь и проверка, и запрос, и понятный отказ.
    ///
    /// Разрешение слетает регулярно, потому что ad-hoc подпись меняется при
    /// каждой пересборке и для системы это каждый раз новое приложение.
    private func ensureMicrophoneAccess() async throws {
        let status = AVCaptureDevice.authorizationStatus(for: .audio)
        logger.notice("Microphone authorization: \(Self.name(of: status), privacy: .public)")

        switch status {
        case .authorized:
            return
        case .notDetermined:
            // Ответ дожидается здесь же, чтобы диктовка продолжилась тем же
            // нажатием, а не требовала нажать клавишу второй раз.
            let granted = await AVCaptureDevice.requestAccess(for: .audio)
            logger.notice("Microphone access granted: \(granted, privacy: .public)")
            guard granted else { throw CaptureError.permissionDenied }
        default:
            // Повторно показать системное окно нельзя, оно спрашивается один
            // раз за всю жизнь разрешения, поэтому остаётся открыть нужный
            // раздел настроек за человека.
            if opensSettingsOnDenial { Self.openMicrophoneSettings() }
            throw CaptureError.permissionDenied
        }
    }

    /// Открывает раздел настроек с доступом к микрофону.
    static func openMicrophoneSettings() {
        guard let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone") else { return }
        NSWorkspace.shared.open(url)
    }

    private static func name(of status: AVAuthorizationStatus) -> String {
        switch status {
        case .authorized: return "authorized"
        case .denied: return "denied"
        case .restricted: return "restricted"
        case .notDetermined: return "notDetermined"
        @unknown default: return "unknown"
        }
    }

    // MARK: - Session (только с controlQueue)

    private func buildAndStartSession() throws {
        guard let device = resolveDevice() else { throw CaptureError.noMicrophone }
        // Имя устройства приватное: у Bluetooth-гарнитуры оно обычно содержит
        // имя владельца, а .notice пишется на диск. Публично идёт только то,
        // что нужно диагностике маршрута. См. docs/security-data-map.md.
        // Тип устройства на macOS у всех одинаковый, поэтому признак встроенного
        // берётся по идентификатору. Само имя приватное: у гарнитуры оно обычно
        // содержит имя владельца, а .notice пишется на диск.
        logger.notice("Capturing from \(device.localizedName, privacy: .private), built-in \(device.uniqueID == Self.builtInDeviceUID, privacy: .public)")

        let session = AVCaptureSession()
        session.beginConfiguration()

        let input = try AVCaptureDeviceInput(device: device)
        guard session.canAddInput(input) else {
            session.commitConfiguration()
            throw CaptureError.deviceUnavailable(device.localizedName)
        }
        session.addInput(input)

        let output = AVCaptureAudioDataOutput()
        // Частота не навязывается устройству, запрашивается только формат
        // отсчётов. Принуждение железа к неродной частоте ломает работу части
        // устройств, включая кодеки Bluetooth, и встроенный микрофон на этой
        // машине отдавал при таком запросе сплошные нули. Пересчёт в частоту
        // моделей делает MicResampler.
        output.audioSettings = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        output.setSampleBufferDelegate(self, queue: sampleQueue)
        guard session.canAddOutput(output) else {
            session.commitConfiguration()
            throw CaptureError.deviceUnavailable(device.localizedName)
        }
        session.addOutput(output)
        session.commitConfiguration()

        errorObserver = NotificationCenter.default.addObserver(
            forName: AVCaptureSession.runtimeErrorNotification,
            object: session,
            queue: nil
        ) { [weak self] notification in
            guard let self else { return }
            let description = (notification.userInfo?[AVCaptureSessionErrorKey] as? NSError)?.localizedDescription
            self.controlQueue.async { self.handleRuntimeError(description) }
        }

        session.startRunning()
        self.session = session
    }

    /// Микрофон из настроек или выбранный автоматически, см. AudioInputDevices.
    ///
    /// От выбранного устройства отказываются, если оно отдаёт полную тишину: на
    /// ноутбуке с закрытой крышкой встроенный микрофон отключён и выдаёт ровно
    /// нули, при этом сессия выглядит совершенно исправной.
    private func resolveDevice() -> AVCaptureDevice? {
        // Выбранное устройство могут отключить между проверкой списка и
        // созданием захвата; тогда идёт автоматическое правило, а не системное
        // устройство, которым может оказаться микрофон гарнитуры.
        let candidates = [microphoneUID, nil].map { AudioInputDevices.preferredCaptureDeviceUID(selected: $0) }
        if !silenceFallbackDone,
           let device = candidates.lazy.compactMap({ $0 }).compactMap({ AVCaptureDevice(uniqueID: $0) }).first {
            overrodeDevice = true
            return device
        }
        overrodeDevice = false
        return AVCaptureDevice.default(for: .audio)
    }

    /// Пересобирает сессию на системном устройстве по умолчанию, когда выбранное
    /// не отдало ни одного ненулевого сэмпла.
    private func fallBackFromSilentDevice() {
        guard active, overrodeDevice, !silenceFallbackDone else { return }
        silenceFallbackDone = true
        logger.error("Selected microphone returned only silence, falling back to the system default")

        if let errorObserver {
            NotificationCenter.default.removeObserver(errorObserver)
            self.errorObserver = nil
        }
        session?.stopRunning()
        session = nil

        do {
            try buildAndStartSession()
            statsLock.lock()
            stats.restarts += 1
            statsLock.unlock()
        } catch {
            statsLock.lock()
            stats.lastError = error.localizedDescription
            statsLock.unlock()
            logger.error("Fallback capture failed: \(error.localizedDescription)")
        }
    }

    private func teardown() {
        active = false
        if let errorObserver {
            NotificationCenter.default.removeObserver(errorObserver)
            self.errorObserver = nil
        }
        session?.stopRunning()
        session = nil
    }

    private func handleRuntimeError(_ description: String?) {
        guard active else { return }
        let text = description ?? "неизвестная ошибка"
        logger.error("Capture session failed: \(text)")

        statsLock.lock()
        stats.lastError = text
        statsLock.unlock()

        guard restartsDone < Self.maxRestarts else {
            logger.error("Capture not restarted after \(Self.maxRestarts) attempts")
            return
        }
        restartsDone += 1

        if let errorObserver {
            NotificationCenter.default.removeObserver(errorObserver)
            self.errorObserver = nil
        }
        session?.stopRunning()
        session = nil

        do {
            try buildAndStartSession()
            statsLock.lock()
            stats.restarts += 1
            statsLock.unlock()
        } catch {
            statsLock.lock()
            stats.lastError = error.localizedDescription
            statsLock.unlock()
            logger.error("Capture restart failed: \(error.localizedDescription)")
        }
    }

    enum CaptureError: LocalizedError {
        case noMicrophone
        case permissionDenied
        case deviceUnavailable(String)

        var errorDescription: String? {
            let locale = EngineLocale.current
            switch self {
            case .noMicrophone:
                return String(localized: "Микрофон не найден. Проверьте устройство ввода в настройках звука.", locale: locale)
            case .permissionDenied:
                return String(localized: "Нет доступа к микрофону. Откройте «Конфиденциальность и безопасность» → «Микрофон» и включите Voca.", locale: locale)
            case .deviceUnavailable(let name):
                return String(localized: "Микрофон «\(name)» занят другим приложением или недоступен.", locale: locale)
            }
        }
    }
}

// MARK: - Буферы

extension MicCapture: AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard let samples = convert(sampleBuffer) else {
            statsLock.lock()
            stats.droppedBuffers += 1
            statsLock.unlock()
            return
        }

        statsLock.lock()
        stats.buffers += 1
        let isFirst = stats.buffers == 1
        let count = stats.buffers
        if !stats.sawSignal, samples.contains(where: { $0 != 0 }) { stats.sawSignal = true }
        let silentSoFar = !stats.sawSignal
        statsLock.unlock()

        // Устройство, не отдавшее ни одного ненулевого сэмпла за первую четверть
        // секунды, молчит само: человек за это время не успел бы замолчать
        // настолько ровно.
        if count == Self.silenceProbeBuffers, silentSoFar {
            controlQueue.async { self.fallBackFromSilentDevice() }
        }

        if isFirst {
            // Момент первого настоящего буфера. Между открытием сессии и им
            // проходит до секунды на Bluetooth-устройстве, и всё это время
            // запись физически пуста.
            controlQueue.async { self.logger.notice("Mic capture receiving audio") }
        }
        onSamples(samples)
    }

    /// Только с `sampleQueue`.
    private func convert(_ sampleBuffer: CMSampleBuffer) -> [Float]? {
        guard let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbd = CMAudioFormatDescriptionGetStreamBasicDescription(description)?.pointee else { return nil }
        let inputFormat = AVAudioFormat(cmAudioFormatDescription: description)

        if !loggedFormat {
            loggedFormat = true
            let isFloat = asbd.mFormatFlags & kAudioFormatFlagIsFloat != 0
            logger.notice(
                """
                Mic stream format: \(asbd.mChannelsPerFrame) ch @ \
                \(asbd.mSampleRate, format: .fixed(precision: 0)) Hz, \
                \(asbd.mBitsPerChannel) bit, float \(isFloat)
                """
            )
            if asbd.mSampleRate != Double(targetSampleRate) || asbd.mChannelsPerFrame != 1 || !isFloat || asbd.mBitsPerChannel != 32 {
                logger.notice("Capture output differs from requested format; resampling")
            }
        }
        if resamplerFormat?.isEqual(inputFormat) != true {
            resampler = MicResampler(from: inputFormat, targetSampleRate: targetSampleRate)
            resamplerFormat = inputFormat
        }
        return resampler?.samples(from: sampleBuffer)
    }
}
