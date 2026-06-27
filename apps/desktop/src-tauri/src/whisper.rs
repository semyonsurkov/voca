use std::io::Write;
use std::path::PathBuf;

#[cfg(target_os = "windows")]
use std::path::Path;

use tauri::{AppHandle, Emitter};

#[cfg(target_os = "windows")]
use std::process::Command;

use crate::paths::{get_model_path, get_models_dir};

#[cfg(target_os = "windows")]
use crate::paths::{get_data_dir, get_executable_dir, get_transcripts_dir, format_timestamp_for_folder};

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

// ── Types ──────────────────────────────────────────────────────────────────

#[derive(serde::Serialize)]
pub struct RepositoryInfo {
    pub id: String,
    pub name: String,
    pub description: String,
}

#[derive(serde::Serialize)]
pub struct ModelInfo {
    pub name: String,
    pub id: String,
    pub size_bytes: u64,
    pub size_formatted: String,
    pub download_url: String,
    pub repo_id: String,
}

#[derive(serde::Serialize)]
pub struct TranscriptionResult {
    pub text: String,
    pub id: String,
}

// ── Windows-only whisper binary helpers ────────────────────────────────────

#[cfg(target_os = "windows")]
fn configure_hidden(cmd: &mut Command) {
    const CREATE_NO_WINDOW: u32 = 0x0800_0000;
    cmd.creation_flags(CREATE_NO_WINDOW);
}

#[cfg(target_os = "windows")]
fn get_whisper_tools_dir() -> Result<PathBuf, String> {
    let tools_dir = get_executable_dir()?.join("tools");
    std::fs::create_dir_all(&tools_dir)
        .map_err(|e| format!("Failed to create tools directory: {}", e))?;
    Ok(tools_dir)
}

#[cfg(target_os = "windows")]
fn find_whisper_path() -> Result<Option<PathBuf>, String> {
    let exe_dir = get_executable_dir()?;
    let tools_dir = get_whisper_tools_dir()?;
    let candidates = [
        tools_dir.join("whisper-cli.exe"),
        exe_dir.join("whisper-cli.exe"),
        tools_dir.join("whisper.exe"),
        exe_dir.join("whisper.exe"),
    ];
    for path in candidates {
        if path.exists() {
            return Ok(Some(path));
        }
    }
    Ok(None)
}

#[cfg(target_os = "windows")]
fn find_file_recursively(root: &Path, file_name: &str) -> Result<Option<PathBuf>, String> {
    if !root.exists() {
        return Ok(None);
    }
    for entry in std::fs::read_dir(root)
        .map_err(|e| format!("Failed to read {:?}: {}", root, e))?
    {
        let path = entry
            .map_err(|e| format!("Failed to read entry: {}", e))?
            .path();
        if path.is_dir() {
            if let Some(found) = find_file_recursively(&path, file_name)? {
                return Ok(Some(found));
            }
        } else if path
            .file_name()
            .and_then(|n| n.to_str())
            .map(|n| n.eq_ignore_ascii_case(file_name))
            .unwrap_or(false)
        {
            return Ok(Some(path));
        }
    }
    Ok(None)
}

#[cfg(target_os = "windows")]
async fn install_whisper_binary() -> Result<PathBuf, String> {
    if let Some(path) = find_whisper_path()? {
        return Ok(path);
    }

    let tools_dir = get_whisper_tools_dir()?;
    let whisper_path = tools_dir.join("whisper-cli.exe");
    if whisper_path.exists() {
        return Ok(whisper_path);
    }

    let temp_dir = std::env::temp_dir();
    let zip_path = temp_dir.join("whisper.zip");
    let extract_dir = temp_dir.join("whisper-extract");
    let _ = std::fs::remove_file(&zip_path);
    let _ = std::fs::remove_dir_all(&extract_dir);

    let url = "https://github.com/ggml-org/whisper.cpp/releases/latest/download/whisper-bin-x64.zip";

    let response = reqwest::get(url)
        .await
        .map_err(|e| format!("Failed to fetch whisper: {}", e))?;
    if !response.status().is_success() {
        return Err(format!("Failed to download whisper: HTTP {}", response.status()));
    }

    let zip_data = response
        .bytes()
        .await
        .map_err(|e| format!("Failed to read zip: {}", e))?;
    std::fs::write(&zip_path, zip_data)
        .map_err(|e| format!("Failed to write zip: {}", e))?;

    let mut ps = Command::new("powershell");
    configure_hidden(&mut ps);
    let output = ps
        .arg("-NoProfile")
        .arg("-Command")
        .arg(format!(
            "Expand-Archive -Path '{}' -DestinationPath '{}' -Force",
            zip_path.display(),
            extract_dir.display()
        ))
        .output()
        .map_err(|e| format!("Failed to extract: {}", e))?;
    let _ = std::fs::remove_file(&zip_path);

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        return Err(format!("Failed to extract zip: {}", stderr));
    }

    let source_exe = find_file_recursively(&extract_dir, "whisper-cli.exe")?
        .or_else(|| find_file_recursively(&extract_dir, "whisper.exe").ok().flatten())
        .ok_or("whisper-cli.exe not found inside archive")?;
    let source_dir = source_exe
        .parent()
        .ok_or("Failed to determine extracted whisper directory")?;

    for entry in std::fs::read_dir(source_dir)
        .map_err(|e| format!("Failed to read extracted dir: {}", e))?
    {
        let p = entry
            .map_err(|e| format!("Failed to read entry: {}", e))?
            .path();
        if !p.is_file() { continue; }
        let name = p.file_name().ok_or("Failed to get file name")?;
        std::fs::copy(&p, tools_dir.join(name))
            .map_err(|e| format!("Failed to copy {:?}: {}", name, e))?;
    }
    let _ = std::fs::remove_dir_all(extract_dir);

    if whisper_path.exists() {
        Ok(whisper_path)
    } else {
        Err("whisper-cli.exe not found after installation".to_string())
    }
}

#[cfg(target_os = "windows")]
async fn ensure_whisper_available() -> Result<PathBuf, String> {
    if let Some(path) = find_whisper_path()? {
        return Ok(path);
    }
    install_whisper_binary().await.map_err(|e| {
        let install_dir = get_executable_dir()
            .map(|d| d.join("tools"))
            .unwrap_or_default();
        format!(
            "whisper CLI runtime not found and automatic installation failed: {}.\n\
             Download it from:\nhttps://github.com/ggerganov/whisper.cpp/releases\n\
             Place the Windows x64 runtime files in: {:?}",
            e, install_dir
        )
    })
}

// ── Temp file cleanup ──────────────────────────────────────────────────────

#[cfg(target_os = "windows")]
fn cleanup_output_files(base: &Path) {
    let _ = std::fs::remove_file(base);
    for ext in ["txt", "json", "srt", "vtt", "lrc", "csv", "wts"] {
        let _ = std::fs::remove_file(base.with_extension(ext));
    }
}

#[cfg(target_os = "windows")]
fn cleanup_temp_files(audio: &Path, base: &Path) {
    let _ = std::fs::remove_file(audio);
    cleanup_output_files(base);
}

// ── Model name display ─────────────────────────────────────────────────────

fn format_model_name(id: &str) -> String {
    match id {
        "tiny" => "Tiny (39MB)".to_string(),
        "base" => "Base (74MB)".to_string(),
        "small" => "Small (244MB)".to_string(),
        "medium" => "Medium (769MB)".to_string(),
        "large-v1" => "Large V1 (3GB)".to_string(),
        "large-v2" => "Large V2 (3GB)".to_string(),
        "large-v3" => "Large V3 (3GB)".to_string(),
        "large-v3-turbo" => "Large V3 Turbo (1.6GB)".to_string(),
        _ => {
            let mut chars = id.chars();
            chars.next().map(|c| c.to_uppercase().to_string() + chars.as_str()).unwrap_or_default()
        }
    }
}

// ── Commands ───────────────────────────────────────────────────────────────

#[tauri::command]
pub fn get_downloaded_models() -> Result<Vec<String>, String> {
    let dir = get_models_dir()?;
    let mut models = Vec::new();
    for entry in std::fs::read_dir(&dir)
        .map_err(|e| format!("Failed to read models directory: {}", e))?
        .flatten()
    {
        let path = entry.path();
        if !path.is_file() { continue; }
        if let Some(name) = path.file_name().and_then(|n| n.to_str()) {
            if let Some(model_name) = name.strip_prefix("ggml-").and_then(|s| s.strip_suffix(".bin")) {
                models.push(model_name.to_string());
            }
        }
    }
    Ok(models)
}

#[tauri::command]
pub fn delete_model(model_name: &str) -> Result<(), String> {
    let path = get_model_path(model_name)?;
    if path.exists() {
        std::fs::remove_file(&path)
            .map_err(|e| format!("Failed to delete model: {}", e))?;
    }
    Ok(())
}

#[tauri::command]
pub fn get_model_size(model_name: &str) -> Result<u64, String> {
    let path = get_model_path(model_name)?;
    if !path.exists() {
        return Ok(0);
    }
    Ok(std::fs::metadata(&path)
        .map_err(|e| format!("Failed to get model metadata: {}", e))?
        .len())
}

#[tauri::command]
pub async fn download_model(
    model_name: &str,
    url: &str,
    expected_size: Option<u64>,
    app: AppHandle,
) -> Result<(), String> {
    let model_path = get_model_path(model_name)?;
    let temp_path = PathBuf::from(format!("{}.part", model_path.display()));
    let _ = std::fs::remove_file(&temp_path);

    let response = reqwest::get(url)
        .await
        .map_err(|e| format!("Failed to fetch model: {}", e))?;
    if !response.status().is_success() {
        return Err(format!("Failed to download model: HTTP {}", response.status()));
    }

    let total_bytes = response.content_length().unwrap_or(0);
    let mut bytes_received: usize = 0;

    {
        let mut file = std::io::BufWriter::new(
            std::fs::File::create(&temp_path)
                .map_err(|e| format!("Failed to create temp model file: {}", e))?,
        );

        use futures_util::StreamExt;
        let mut stream = response.bytes_stream();
        while let Some(chunk) = stream.next().await {
            let chunk = chunk.map_err(|e| {
                let _ = std::fs::remove_file(&temp_path);
                format!("Failed to read chunk: {}", e)
            })?;
            file.write_all(&chunk).map_err(|e| {
                let _ = std::fs::remove_file(&temp_path);
                format!("Failed to write chunk: {}", e)
            })?;
            bytes_received += chunk.len();
            if total_bytes > 0 {
                let progress = bytes_received as f64 / total_bytes as f64 * 100.0;
                let _ = app.emit("model-download-progress", progress);
            }
        }

        file.flush().map_err(|e| {
            let _ = std::fs::remove_file(&temp_path);
            format!("Failed to flush file: {}", e)
        })?;
    }

    let actual_size = std::fs::metadata(&temp_path)
        .map_err(|e| format!("Failed to verify downloaded model: {}", e))?
        .len();

    let expected = expected_size.or(if total_bytes > 0 { Some(total_bytes) } else { None });
    if let Some(exp) = expected {
        if actual_size != exp {
            let _ = std::fs::remove_file(&temp_path);
            return Err(format!(
                "Downloaded model is incomplete or corrupted (expected {} bytes, got {}). Download it again.",
                exp, actual_size
            ));
        }
    }
    if actual_size == 0 {
        let _ = std::fs::remove_file(&temp_path);
        return Err("Downloaded model is empty. Download it again.".to_string());
    }

    if model_path.exists() {
        std::fs::remove_file(&model_path)
            .map_err(|e| format!("Failed to remove old model: {}", e))?;
    }
    std::fs::rename(&temp_path, &model_path).map_err(|e| {
        let _ = std::fs::remove_file(&temp_path);
        format!("Failed to finalize model file: {}", e)
    })?;

    Ok(())
}

#[tauri::command]
pub fn get_available_repositories() -> Vec<RepositoryInfo> {
    vec![
        RepositoryInfo {
            id: "ggerganov/whisper.cpp".to_string(),
            name: "whisper.cpp (официальный)".to_string(),
            description: "Оригинальные модели от OpenAI, поддержка всех языков".to_string(),
        },
        RepositoryInfo {
            id: "Mykovchenkov/Whisper-For-Everyone".to_string(),
            name: "Whisper For Everyone".to_string(),
            description: "Улучшенная поддержка русского языка и других".to_string(),
        },
    ]
}

#[tauri::command]
pub async fn get_available_models(repo_id: Option<String>) -> Result<Vec<ModelInfo>, String> {
    let repo_id = repo_id.unwrap_or_else(|| "ggerganov/whisper.cpp".to_string());
    let api_url = format!("https://huggingface.co/api/models/{}/tree/main", repo_id);

    let response = reqwest::get(&api_url)
        .await
        .map_err(|e| format!("Failed to fetch models list: {}", e))?;
    if !response.status().is_success() {
        return Err(format!("HuggingFace API returned HTTP {}", response.status()));
    }

    #[derive(serde::Deserialize)]
    struct TreeFile {
        #[serde(rename = "type")]
        file_type: String,
        path: String,
        size: Option<u64>,
    }

    let files: Vec<TreeFile> = response
        .json()
        .await
        .map_err(|e| format!("Failed to parse API response: {}", e))?;

    let models = files
        .into_iter()
        .filter(|f| {
            f.file_type == "file"
                && f.path.starts_with("ggml-")
                && f.path.ends_with(".bin")
                && !f.path.contains(".en.")
        })
        .map(|f| {
            let model_id = f.path
                .strip_prefix("ggml-")
                .and_then(|s| s.strip_suffix(".bin"))
                .unwrap_or(&f.path)
                .to_string();
            let size = f.size.unwrap_or(0);
            let size_formatted = if size >= 1_000_000_000 {
                format!("{:.1} GB", size as f64 / 1_000_000_000.0)
            } else if size >= 1_000_000 {
                format!("{:.0} MB", size as f64 / 1_000_000.0)
            } else {
                format!("{:.0} KB", size as f64 / 1_000.0)
            };
            ModelInfo {
                name: format_model_name(&model_id),
                download_url: format!(
                    "https://huggingface.co/{}/resolve/main/{}",
                    repo_id, f.path
                ),
                repo_id: repo_id.clone(),
                id: model_id,
                size_bytes: size,
                size_formatted,
            }
        })
        .collect();

    Ok(models)
}

#[tauri::command]
pub fn check_whisper() -> Result<bool, String> {
    #[cfg(target_os = "windows")]
    return Ok(find_whisper_path()?.is_some());

    #[cfg(not(target_os = "windows"))]
    Ok(false)
}

#[tauri::command]
pub async fn download_whisper() -> Result<String, String> {
    #[cfg(target_os = "windows")]
    {
        let path = install_whisper_binary().await?;
        return Ok(format!("whisper runtime installed at: {:?}", path));
    }

    #[cfg(not(target_os = "windows"))]
    Err("Offline mode is not yet available on macOS".to_string())
}

#[cfg(target_os = "windows")]
const FAST_THREADS: u32 = 12;
#[cfg(target_os = "windows")]
const ACCURATE_THREADS: u32 = 8;

#[tauri::command]
#[allow(unused_variables)]
pub async fn transcribe_offline(
    audio_data: Vec<u8>,
    model_name: &str,
    app: AppHandle,
    fast_mode: Option<bool>,
    recognition_language: Option<String>,
) -> Result<TranscriptionResult, String> {
    #[cfg(not(target_os = "windows"))]
    return Err(
        "Offline transcription is not yet available on macOS. Please use online mode.".to_string(),
    );

    #[cfg(target_os = "windows")]
    {
        let _ = app.emit("transcription-progress", 0.0);

        let model_path = get_model_path(model_name)?;
        if !model_path.exists() {
            return Err(format!("Model file not found: {:?}", model_path));
        }

        let voca_temp = get_data_dir()?.join("temp");
        std::fs::create_dir_all(&voca_temp)
            .map_err(|e| format!("Failed to create temp dir: {}", e))?;

        let timestamp = std::time::SystemTime::now()
            .duration_since(std::time::UNIX_EPOCH)
            .map_err(|e| format!("Failed to get time: {}", e))?
            .as_millis();

        let audio_path = voca_temp.join(format!("voca_{}.wav", timestamp));
        let output_base = voca_temp.join(format!("voca_{}", timestamp));
        let output_path = output_base.with_extension("txt");

        {
            let mut file = std::io::BufWriter::new(
                std::fs::File::create(&audio_path)
                    .map_err(|e| format!("Failed to create temp audio file: {}", e))?,
            );
            file.write_all(&audio_data)
                .map_err(|e| format!("Failed to write audio data: {}", e))?;
            file.flush()
                .map_err(|e| format!("Failed to flush audio file: {}", e))?;
        }

        let exe_path = match ensure_whisper_available().await {
            Ok(p) => p,
            Err(e) => {
                cleanup_temp_files(&audio_path, &output_base);
                return Err(e);
            }
        };

        cleanup_output_files(&output_base);

        let fast = fast_mode.unwrap_or(false);
        let threads = if fast { FAST_THREADS } else { ACCURATE_THREADS };
        let lang = recognition_language
            .as_deref()
            .map(str::trim)
            .filter(|s| !s.is_empty())
            .unwrap_or("auto");

        let mut cmd = Command::new(&exe_path);
        configure_hidden(&mut cmd);
        cmd.arg("-m").arg(&model_path)
           .arg("-f").arg(&audio_path)
           .arg("-otxt")
           .arg("-of").arg(&output_base)
           .arg("-l").arg(lang)
           .arg("-t").arg(threads.to_string())
           .arg("-nt")
           .arg("-np");

        let output = match cmd.output() {
            Ok(o) => o,
            Err(e) => {
                cleanup_temp_files(&audio_path, &output_base);
                return Err(format!("Failed to execute whisper: {}", e));
            }
        };

        if !output.status.success() {
            let stderr = String::from_utf8_lossy(&output.stderr);
            let stdout = String::from_utf8_lossy(&output.stdout);
            let model_size = std::fs::metadata(&model_path).map(|m| m.len()).unwrap_or(0);
            cleanup_temp_files(&audio_path, &output_base);

            if stderr.contains("failed to initialize whisper context") {
                return Err(format!(
                    "Whisper could not load the '{}' model. The model file may be incomplete or \
                     corrupted (current size: {} bytes). Delete this model in Settings and download it again.\n\nstderr:\n{}",
                    model_name, model_size, stderr
                ));
            }
            return Err(format!("Whisper failed:\n{}\n{}", stdout, stderr));
        }

        if !output_path.exists() {
            let stdout = String::from_utf8_lossy(&output.stdout);
            let stderr = String::from_utf8_lossy(&output.stderr);
            cleanup_temp_files(&audio_path, &output_base);
            return Err(format!(
                "Whisper finished without creating transcript file.\nstdout:\n{}\nstderr:\n{}",
                stdout, stderr
            ));
        }

        let text = match std::fs::read_to_string(&output_path) {
            Ok(t) => t,
            Err(e) => {
                cleanup_temp_files(&audio_path, &output_base);
                return Err(format!("Failed to read output file: {}", e));
            }
        };

        let folder_name = format_timestamp_for_folder(timestamp);
        let transcript_dir = get_transcripts_dir()?.join(&folder_name);
        std::fs::create_dir_all(&transcript_dir)
            .map_err(|e| format!("Failed to create transcript directory: {}", e))?;

        std::fs::copy(&audio_path, transcript_dir.join("audio.wav"))
            .map_err(|e| format!("Failed to copy audio file: {}", e))?;

        cleanup_output_files(&output_base);
        let _ = std::fs::remove_file(&audio_path);

        let result: String = text
            .lines()
            .map(str::trim)
            .filter(|l| !l.is_empty())
            .collect::<Vec<_>>()
            .join(" ");

        let _ = app.emit("transcription-progress", 100.0);
        Ok(TranscriptionResult { text: result, id: folder_name })
    }
}
