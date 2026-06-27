#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct OnlineTranscriptionRequest {
    pub endpoint: String,
    pub api_key: String,
    pub model: String,
    pub file_name: String,
    pub language: Option<String>,
    pub audio_bytes: Vec<u8>,
}

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
pub struct OnlineTranscriptionResponse {
    pub text: String,
    pub remaining_requests: Option<String>,
    pub limit_requests: Option<String>,
    pub reset_requests: Option<String>,
    pub remaining_tokens: Option<String>,
}

#[tauri::command]
pub async fn transcribe_online_audio(
    request: OnlineTranscriptionRequest,
) -> Result<OnlineTranscriptionResponse, String> {
    let file_part = reqwest::multipart::Part::bytes(request.audio_bytes)
        .file_name(request.file_name.clone())
        .mime_str("audio/wav")
        .map_err(|e| format!("Failed to prepare audio payload: {}", e))?;

    let mut form = reqwest::multipart::Form::new()
        .part("file", file_part)
        .text("model", request.model.clone());

    if let Some(lang) = request
        .language
        .as_ref()
        .map(|s| s.trim().to_string())
        .filter(|s| !s.is_empty())
    {
        form = form.text("language", lang);
    }

    let client = reqwest::Client::new();
    let response = client
        .post(&request.endpoint)
        .bearer_auth(&request.api_key)
        .multipart(form)
        .send()
        .await
        .map_err(|e| format!("Failed to send transcription request: {}", e))?;

    let headers = response.headers().clone();
    let status = response.status();
    let body = response
        .text()
        .await
        .map_err(|e| format!("Failed to read transcription response: {}", e))?;

    if !status.is_success() {
        let message = serde_json::from_str::<serde_json::Value>(&body)
            .ok()
            .and_then(|v| {
                v.get("error")
                    .and_then(|e| {
                        e.as_str()
                            .map(str::to_string)
                            .or_else(|| e.get("message").and_then(|m| m.as_str()).map(str::to_string))
                    })
                    .or_else(|| v.get("message").and_then(|m| m.as_str()).map(str::to_string))
            })
            .unwrap_or_else(|| body.clone());
        return Err(format!("HTTP {}: {}", status, message));
    }

    let payload = serde_json::from_str::<serde_json::Value>(&body)
        .map_err(|e| format!("Failed to parse transcription response: {}", e))?;

    let text = payload
        .get("text")
        .and_then(|v| v.as_str())
        .unwrap_or_default()
        .to_string();

    let read_header = |name: &str| {
        headers
            .get(name)
            .and_then(|v| v.to_str().ok())
            .map(|v| v.trim().to_string())
            .filter(|v| !v.is_empty())
    };

    Ok(OnlineTranscriptionResponse {
        text,
        remaining_requests: read_header("x-ratelimit-remaining-requests")
            .or_else(|| read_header("ratelimit-remaining-requests")),
        limit_requests: read_header("x-ratelimit-limit-requests")
            .or_else(|| read_header("ratelimit-limit-requests")),
        reset_requests: read_header("x-ratelimit-reset-requests")
            .or_else(|| read_header("ratelimit-reset-requests")),
        remaining_tokens: read_header("x-ratelimit-remaining-tokens")
            .or_else(|| read_header("ratelimit-remaining-tokens")),
    })
}
