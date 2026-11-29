// Общие части движка: разбор значений командной строки, коды отказа, вывод
// JSON и пути внутри бандла. Вынесено из точки входа, потому что и пакетный
// режим, и долгоживущий процесс отвечают одними и теми же объектами.

import Darwin
import Foundation

// MARK: - Опции

struct EngineOptions {
    var json = false
    var model: RecognitionModel = .default
    var language: RecognitionLanguage = .auto
    var manifests: URL?
    /// Сколько секунд простоя держать модель в памяти. По умолчанию десять
    /// минут; выгрузку отключает только явный ноль.
    var idleUnloadSeconds: Int = EngineOptions.defaultIdleUnloadSeconds

    static let defaultIdleUnloadSeconds = 10 * 60

    static let usage = """
    voca-asr — распознавание речи без интерфейса

    Использование:
      voca-asr transcribe <файл.wav> [--json] [--model parakeet|qwen|gigaam] [--language auto|ru|en|de|fr|es] [--manifests <каталог>]
      voca-asr status [--json] [--manifests <каталог>]
      voca-asr serve [--model ...] [--language ...] [--manifests <каталог>] [--idle-unload <секунды>]
      voca-asr --version

    Без команды движок переходит в serve: читает JSON-строки из stdin и пишет
    события в stdout. Модели берутся из тех же каталогов, что у приложения.
    Отсутствующая модель не скачивается: движок сообщает, где её взять.
    """

    /// Каталог манифестов. Внутри `Voca.app` это `Contents/Resources` рядом с
    /// бинарником. Вне бандла каталог обязан прийти флагом `--manifests`:
    /// угадывать чужую установку нельзя, иначе проверка сумм молча выключится.
    func resolvedManifests() -> URL {
        if let manifests { return manifests }
        return engineBundleDirectory().appendingPathComponent("Resources", isDirectory: true)
    }
}

// MARK: - Ошибки и коды

struct EngineFailure: Error {
    let code: String
    let message: String
    let exitCode: Int32

    static func usage(_ message: String) -> EngineFailure {
        EngineFailure(code: "usage", message: message, exitCode: EngineExitCode.usage)
    }

    static func fileNotFound(_ path: String) -> EngineFailure {
        EngineFailure(code: "file_not_found", message: "файл не найден: \(path)", exitCode: EngineExitCode.fileNotFound)
    }

    @MainActor
    static func from(_ error: Error, model: RecognitionModel) -> EngineFailure {
        guard let error = error as? TranscriptionError else {
            return EngineFailure(code: "internal", message: error.localizedDescription, exitCode: EngineExitCode.failure)
        }
        switch error {
        case .modelNotDownloaded:
            // Путь называется целиком: по нему человек кладёт веса руками на
            // машине без сети, а клиент показывает сообщение как есть.
            let directory = (try? SpeechRecognizer.shared.cacheDirectory(for: model))?.path
                ?? "каталог модели приложения"
            return EngineFailure(
                code: "model_missing",
                message: "модель \(model.cliName) не найдена на диске. Положите файлы в \(directory) или загрузите модель в настройках Voca",
                exitCode: EngineExitCode.modelMissing)
        case .modelManifestUnavailable(let reason):
            return EngineFailure(code: "manifest_unavailable", message: reason, exitCode: EngineExitCode.integrity)
        case .modelIntegrityFailed(let files):
            return EngineFailure(
                code: "integrity_mismatch",
                message: "файлы модели не совпали с контрольными суммами: \(files)",
                exitCode: EngineExitCode.integrity)
        case .modelHasUnexpectedFiles(let files):
            return EngineFailure(
                code: "integrity_mismatch",
                message: "в каталоге модели лежат посторонние файлы: \(files)",
                exitCode: EngineExitCode.integrity)
        case .localModelUnavailable(let message):
            return EngineFailure(code: "engine_failed", message: message, exitCode: EngineExitCode.failure)
        case .silentRecording:
            return EngineFailure(code: "silent", message: "речь не обнаружена", exitCode: EngineExitCode.failure)
        }
    }
}

enum EngineExitCode {
    static let failure: Int32 = 1
    static let usage: Int32 = 2
    static let modelMissing: Int32 = 3
    static let integrity: Int32 = 4
    static let fileNotFound: Int32 = 6
}

// MARK: - Вывод

/// Строка JSON в стандартный вывод. В протокольном режиме это единственный
/// допустимый вывод: всё остальное уходит в stderr.
func writeJSON(_ payload: [String: Any]) {
    guard let data = try? JSONSerialization.data(
        withJSONObject: payload,
        options: [.sortedKeys, .withoutEscapingSlashes]
    ) else { return }
    FileHandle.standardOutput.write(data)
    FileHandle.standardOutput.write(Data("\n".utf8))
}

func writeJSONError(_ code: String, _ message: String) {
    writeJSON(["event": "error", "code": code, "message": message])
}

// MARK: - Версия и каталоги

/// Каталог `Contents` внутри `Voca.app`: оттуда же читаются `Info.plist` и
/// `Resources`. Вне бандла возвращает каталог уровнем выше бинарника.
///
/// Путь берётся у самого исполняемого файла, а не из `argv[0]`: при запуске
/// по имени через `PATH` в `argv[0]` лежит `voca-asr` без каталога, и путь к
/// манифестам и файлу версии считался бы от текущего каталога.
func engineBundleDirectory() -> URL {
    executableURL()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
}

private func executableURL() -> URL {
    var size = UInt32(PATH_MAX)
    var buffer = [CChar](repeating: 0, count: Int(PATH_MAX))
    let raw: String
    if _NSGetExecutablePath(&buffer, &size) == 0 {
        raw = String(cString: buffer)
    } else {
        raw = CommandLine.arguments[0]
    }
    let candidate = raw.hasPrefix("/")
        ? URL(fileURLWithPath: raw)
        : URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent(raw)
    return candidate.standardizedFileURL.resolvingSymlinksInPath()
}

/// Версия приложения из `Contents/Info.plist`. Установленная копия лежит в
/// `~/.local/bin` без бандла, поэтому рядом с библиотекой install-engine.sh
/// кладёт файл `version`: иначе клиент не смог бы сравнить её с приложением.
/// Вне обоих мест честно `dev`.
func engineVersion() -> String {
    let directory = engineBundleDirectory()
    if let version = versionFromInfoPlist(in: directory) { return version }
    let sidecar = directory.appendingPathComponent("lib/voca-asr/version")
    if let version = try? String(contentsOf: sidecar, encoding: .utf8)
        .trimmingCharacters(in: .whitespacesAndNewlines),
       !version.isEmpty {
        return version
    }
    return "dev"
}

private func versionFromInfoPlist(in directory: URL) -> String? {
    let info = directory.appendingPathComponent("Info.plist")
    guard let data = try? Data(contentsOf: info),
          let plist = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
          let version = plist["CFBundleShortVersionString"] as? String else { return nil }
    return version
}

// MARK: - Разбор значений

extension RecognitionModel {
    /// Имя для вызывающего процесса: короткое и без внутренних суффиксов
    /// версии, чтобы клиент не знал перечисление приложения.
    var cliName: String {
        switch self {
        case .parakeetV3: return "parakeet"
        case .qwen06b: return "qwen"
        case .gigaamV4: return "gigaam"
        }
    }

    static func parse(_ value: String) throws -> RecognitionModel {
        switch value.lowercased() {
        case "parakeet", "parakeetv3": return .parakeetV3
        case "qwen", "qwen3", "qwen06b": return .qwen06b
        case "gigaam", "gigaamv3", "gigaamv4": return .gigaamV4
        default:
            throw EngineFailure.usage("неизвестная модель \(value). Допустимые: parakeet, qwen, gigaam")
        }
    }
}

extension RecognitionLanguage {
    static func parse(_ value: String) throws -> RecognitionLanguage {
        guard let language = RecognitionLanguage(rawValue: value.lowercased()) else {
            throw EngineFailure.usage("неизвестный язык \(value). Допустимые: auto, ru, en, de, fr, es")
        }
        return language
    }
}
