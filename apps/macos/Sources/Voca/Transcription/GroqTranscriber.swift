import Foundation

/// Sends audio data to the Groq Whisper API and returns the transcription.
/// Port of apps/desktop/src-tauri/src/transcription.rs
/// NOTE: Unlike the Rust version, we use the correct MIME type (audio/wav) — not hardcoded.
struct GroqTranscriber {
    static let groqEndpoint = URL(string: "https://api.groq.com/openai/v1/audio/transcriptions")!
    static let openAIEndpoint = URL(string: "https://api.openai.com/v1/audio/transcriptions")!

    private static let session: URLSession = {
        let config = URLSessionConfiguration.default
        config.timeoutIntervalForRequest = 60
        config.timeoutIntervalForResource = 120
        return URLSession(configuration: config)
    }()

    // MARK: - Transcribe

    static func transcribe(
        audioData: Data,
        filename: String = "audio.wav",
        model: String = "whisper-large-v3-turbo",
        language: String? = nil,
        prompt: String? = nil,
        apiKey: String,
        endpoint: URL = groqEndpoint
    ) async throws -> TranscriptionResult {
        var request = URLRequest(url: endpoint)
        request.httpMethod = "POST"
        request.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let boundary = UUID().uuidString
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.httpBody = buildMultipartBody(
            audioData: audioData,
            filename: filename,
            model: model,
            language: language,
            prompt: prompt,
            boundary: boundary
        )

        let (data, response) = try await session.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw TranscriptionError.invalidResponse
        }

        // Extract rate-limit snapshot from headers
        let snapshot = RateLimitSnapshot(headers: http.allHeaderFields)

        guard http.statusCode == 200 else {
            let body = String(data: data, encoding: .utf8) ?? "(no body)"
            throw TranscriptionError.apiError(statusCode: http.statusCode, body: body)
        }

        struct GroqResponse: Decodable { let text: String }
        let decoded = try JSONDecoder().decode(GroqResponse.self, from: data)

        return TranscriptionResult(text: decoded.text, rateLimitSnapshot: snapshot)
    }

    // MARK: - Multipart body

    private static func buildMultipartBody(
        audioData: Data,
        filename: String,
        model: String,
        language: String?,
        prompt: String?,
        boundary: String
    ) -> Data {
        var body = Data()

        func append(_ string: String) {
            body.append(Data(string.utf8))
        }

        // file field
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"file\"; filename=\"\(filename)\"\r\n")
        append("Content-Type: audio/wav\r\n\r\n")
        body.append(audioData)
        append("\r\n")

        // model field
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"model\"\r\n\r\n")
        append("\(model)\r\n")

        // response_format field
        append("--\(boundary)\r\n")
        append("Content-Disposition: form-data; name=\"response_format\"\r\n\r\n")
        append("json\r\n")

        // language field (optional)
        if let lang = language {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"language\"\r\n\r\n")
            append("\(lang)\r\n")
        }

        // Whisper treats this as a style/context sample rather than a chat command.
        // A short, correctly punctuated example nudges it towards readable dictation.
        if let prompt, !prompt.isEmpty {
            append("--\(boundary)\r\n")
            append("Content-Disposition: form-data; name=\"prompt\"\r\n\r\n")
            append("\(prompt)\r\n")
        }

        append("--\(boundary)--\r\n")
        return body
    }
}

// MARK: - Supporting types

struct TranscriptionResult {
    let text: String
    let rateLimitSnapshot: RateLimitSnapshot
}

struct RateLimitSnapshot {
    var remainingRequests: Int?
    var limitRequests: Int?
    var remainingTokens: Int?
    var limitTokens: Int?
    var resetRequestsAt: String?

    init(headers: [AnyHashable: Any]) {
        remainingRequests = (headers["x-ratelimit-remaining-requests"] as? String).flatMap(Int.init)
        limitRequests = (headers["x-ratelimit-limit-requests"] as? String).flatMap(Int.init)
        remainingTokens = (headers["x-ratelimit-remaining-tokens"] as? String).flatMap(Int.init)
        limitTokens = (headers["x-ratelimit-limit-tokens"] as? String).flatMap(Int.init)
        resetRequestsAt = headers["x-ratelimit-reset-requests"] as? String
    }
}

enum TranscriptionError: LocalizedError, Equatable {
    case noApiKey
    case invalidResponse
    case apiError(statusCode: Int, body: String)
    case rateLimitExceeded
    case localModelUnavailable(String)
    case silentRecording
    case unknownProvider(String)

    var errorDescription: String? {
        let locale = LocalizationManager.currentLocale
        switch self {
        case .noApiKey:
            return String(localized: "API-ключ не настроен. Добавьте его в Настройки → Провайдеры.", locale: locale)
        case .invalidResponse:
            return String(localized: "Некорректный ответ от сервера.", locale: locale)
        case .apiError(let code, _):
            if code == 401 || code == 403 {
                return String(localized: "Сервис отклонил API-ключ. Проверьте ключ в настройках.", locale: locale)
            }
            if code == 429 {
                return String(localized: "Лимит запросов исчерпан. Попробуйте немного позже.", locale: locale)
            }
            return String(localized: "Сервис распознавания временно недоступен (код \(code)).", locale: locale)
        case .rateLimitExceeded:
            return String(localized: "Лимит Groq исчерпан. Добавьте ключ OpenAI для автоматического резерва или попробуйте позже.", locale: locale)
        case .localModelUnavailable(let message):
            return String(localized: "Не удалось запустить локальное распознавание: \(message)", locale: locale)
        case .silentRecording:
            return String(localized: "Речь не обнаружена.", locale: locale)
        case .unknownProvider(let name):
            return String(localized: "Неизвестный провайдер: \(name). Проверь настройки речевого профиля.", locale: locale)
        }
    }
}
