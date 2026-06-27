use crate::paths::get_transcripts_dir;

#[derive(serde::Serialize, serde::Deserialize)]
pub struct TranscriptMetadata {
    pub id: String,
    pub transcript: String,
    pub word_count: u32,
    pub character_count: u32,
    pub duration_seconds: u32,
    pub transcription_mode: String,
    pub recognition_language: Option<String>,
    pub target_app: Option<String>,
    pub created_at: String,
}

#[tauri::command]
pub async fn save_transcript_with_audio(
    _transcript: String,
    audio_data: Vec<u8>,
    metadata: TranscriptMetadata,
) -> Result<String, String> {
    let transcripts_dir = get_transcripts_dir()?;
    let dir = transcripts_dir.join(&metadata.id);

    std::fs::create_dir_all(&dir)
        .map_err(|e| format!("Failed to create transcript directory: {}", e))?;

    std::fs::write(dir.join("audio.wav"), audio_data)
        .map_err(|e| format!("Failed to write audio file: {}", e))?;

    let metadata_json = serde_json::to_string_pretty(&metadata)
        .map_err(|e| format!("Failed to serialize metadata: {}", e))?;
    std::fs::write(dir.join("metadata.json"), metadata_json)
        .map_err(|e| format!("Failed to write metadata file: {}", e))?;

    Ok(dir.to_string_lossy().to_string())
}

#[tauri::command]
pub async fn delete_transcript(id: String) -> Result<bool, String> {
    let dir = get_transcripts_dir()?.join(&id);
    if dir.exists() {
        std::fs::remove_dir_all(&dir)
            .map_err(|e| format!("Failed to delete transcript directory: {}", e))?;
        Ok(true)
    } else {
        Ok(false)
    }
}

#[tauri::command]
pub async fn open_transcripts_folder() -> Result<(), String> {
    let dir = get_transcripts_dir()?;

    #[cfg(target_os = "windows")]
    std::process::Command::new("explorer")
        .arg(dir)
        .spawn()
        .map_err(|e| format!("Failed to open folder: {}", e))?;

    #[cfg(not(target_os = "windows"))]
    std::process::Command::new("open")
        .arg(dir)
        .spawn()
        .map_err(|e| format!("Failed to open folder: {}", e))?;

    Ok(())
}

#[tauri::command]
pub async fn open_transcript_folder(id: String) -> Result<(), String> {
    let dir = get_transcripts_dir()?.join(&id);
    if !dir.exists() {
        return Err("Transcript folder not found".to_string());
    }

    #[cfg(target_os = "windows")]
    std::process::Command::new("explorer")
        .arg(&dir)
        .spawn()
        .map_err(|e| format!("Failed to open folder: {}", e))?;

    #[cfg(not(target_os = "windows"))]
    std::process::Command::new("open")
        .arg(&dir)
        .spawn()
        .map_err(|e| format!("Failed to open folder: {}", e))?;

    Ok(())
}

#[tauri::command]
pub async fn check_transcript_folder_exists(id: String) -> Result<bool, String> {
    Ok(get_transcripts_dir()?.join(&id).exists())
}

#[tauri::command]
pub async fn get_existing_transcript_ids() -> Result<Vec<String>, String> {
    let dir = get_transcripts_dir()?;
    let mut ids = Vec::new();
    if let Ok(entries) = std::fs::read_dir(&dir) {
        for entry in entries.flatten() {
            if entry.path().is_dir() {
                if let Ok(name) = entry.file_name().into_string() {
                    ids.push(name);
                }
            }
        }
    }
    Ok(ids)
}
