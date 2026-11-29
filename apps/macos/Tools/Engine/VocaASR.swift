// Исполняемый файл движка: распознавание без интерфейса.
//
// Нужен инструментам, которые не хотят запускать приложение и имитировать
// клавиши. Два режима: пакетный (`transcribe <файл>`, `status`) и долгоживущий
// (`serve`), где команды и события идут строками JSON. Модели, проверка
// контрольных сумм и параметры декодирования те же, что в приложении: за это
// отвечает общий каталог Sources/VocaEngine.

import Foundation

@main
struct VocaASR {
    @MainActor
    static func main() async {
        // До первой загрузки модели: ONNX Runtime иначе заводит базу
        // телеметрии и временный журнал в домашнем каталоге.
        ONNXRuntimePrivacy.disableTelemetry()
        // Без --json в stdout попадает только распознанный текст: клиент,
        // читающий его как текст, не должен получить строку JSON с ошибкой.
        let wantsJSON = CommandLine.arguments.contains("--json")
        do {
            try await run(Array(CommandLine.arguments.dropFirst()))
        } catch let failure as EngineFailure {
            FileHandle.standardError.write(Data("ошибка: \(failure.message)\n".utf8))
            if wantsJSON { writeJSONError(failure.code, failure.message) }
            exit(failure.exitCode)
        } catch {
            FileHandle.standardError.write(Data("ошибка: \(error.localizedDescription)\n".utf8))
            if wantsJSON { writeJSONError("internal", error.localizedDescription) }
            exit(EngineExitCode.failure)
        }
    }

    @MainActor
    private static func run(_ arguments: [String]) async throws {
        var options = EngineOptions()
        var command: Command?

        var index = 0
        while index < arguments.count {
            let argument = arguments[index]
            switch argument {
            case "--version":
                print(engineVersion())
                return
            case "--help", "-h":
                print(EngineOptions.usage)
                return
            case "--json":
                options.json = true
            case "--model":
                index += 1
                guard index < arguments.count else { throw EngineFailure.usage("после --model нужна модель") }
                options.model = try RecognitionModel.parse(arguments[index])
            case "--language":
                index += 1
                guard index < arguments.count else { throw EngineFailure.usage("после --language нужен язык") }
                options.language = try RecognitionLanguage.parse(arguments[index])
            case "--manifests":
                index += 1
                guard index < arguments.count else { throw EngineFailure.usage("после --manifests нужен каталог") }
                options.manifests = URL(fileURLWithPath: arguments[index], isDirectory: true)
            case "--idle-unload":
                index += 1
                guard index < arguments.count else { throw EngineFailure.usage("после --idle-unload нужно число секунд") }
                guard let seconds = Int(arguments[index]), seconds >= 0 else {
                    throw EngineFailure.usage("после --idle-unload нужно неотрицательное число секунд")
                }
                options.idleUnloadSeconds = seconds
            case "transcribe":
                index += 1
                guard index < arguments.count else { throw EngineFailure.usage("после transcribe нужен путь к файлу WAV") }
                command = .transcribe(URL(fileURLWithPath: arguments[index]))
            case "status":
                command = .status
            case "serve":
                command = .serve
            default:
                throw EngineFailure.usage("неизвестный аргумент \(argument)")
            }
            index += 1
        }

        switch command {
        case .transcribe(let file):
            try await transcribe(file: file, options: options)
        case .status:
            status(options: options)
        case .serve, .none:
            // Без команды движок становится долгоживущим процессом: так его
            // запускает клиент, которому нужны повторные диктовки.
            let engine = HeadlessEngine(options: options)
            await engine.run()
        }
    }

    // MARK: - Пакетный режим

    @MainActor
    private static func transcribe(file: URL, options: EngineOptions) async throws {
        ModelIntegrity.manifestsDirectory = options.resolvedManifests()
        let result = try await FileTranscriber.transcribe(
            file: file,
            model: options.model,
            language: options.language,
            ensureModel: {
                guard SpeechRecognizer.shared.loadedModel != options.model else { return }
                do {
                    try await SpeechRecognizer.shared.load(options.model)
                } catch {
                    throw EngineFailure.from(error, model: options.model)
                }
            })

        guard options.json else {
            print(result.text)
            return
        }
        var payload: [String: Any] = [
            "event": "text",
            "value": result.text,
            "empty": result.empty,
            "model": options.model.cliName,
        ]
        if let durationMs = result.durationMs { payload["durationMs"] = durationMs }
        writeJSON(payload)
    }

    /// Что установлено и где движок ищет манифесты. Вызывающему процессу это
    /// нужно, чтобы показать человеку причину отказа до диктовки, а не после:
    /// пути к моделям живут в приложении, и клиент не должен знать их сам.
    @MainActor
    private static func status(options: EngineOptions) {
        let manifests = options.resolvedManifests()
        ModelIntegrity.manifestsDirectory = manifests
        let models = RecognitionModel.allCases.map { model in
            ["model": model.cliName, "installed": SpeechRecognizer.shared.isInstalled(model)]
        }
        guard options.json else {
            for entry in models {
                let installed = entry["installed"] as? Bool == true ? "установлена" : "нет"
                print("\(entry["model"] ?? ""): \(installed)")
            }
            print("манифесты: \(manifests.path)")
            return
        }
        writeJSON([
            "event": "status",
            "version": engineVersion(),
            "manifests": manifests.path,
            "models": models,
        ])
    }
}

private enum Command {
    case transcribe(URL)
    case status
    case serve
}
