use std::path::PathBuf;

pub fn get_data_dir() -> Result<PathBuf, String> {
    let data_dir = dirs::data_local_dir().ok_or("Failed to get data directory")?;
    let voca_dir = data_dir.join("voca");
    std::fs::create_dir_all(&voca_dir)
        .map_err(|e| format!("Failed to create voca directory: {}", e))?;
    Ok(voca_dir)
}

pub fn get_models_dir() -> Result<PathBuf, String> {
    let models_dir = get_data_dir()?.join("models");
    std::fs::create_dir_all(&models_dir)
        .map_err(|e| format!("Failed to create models directory: {}", e))?;
    Ok(models_dir)
}

pub fn get_transcripts_dir() -> Result<PathBuf, String> {
    let transcripts_dir = get_data_dir()?.join("transcripts");
    std::fs::create_dir_all(&transcripts_dir)
        .map_err(|e| format!("Failed to create transcripts directory: {}", e))?;
    Ok(transcripts_dir)
}

pub fn get_model_path(model_name: &str) -> Result<PathBuf, String> {
    Ok(get_models_dir()?.join(format!("ggml-{}.bin", model_name)))
}

#[cfg(target_os = "windows")]
pub fn get_executable_dir() -> Result<PathBuf, String> {
    let mut exe_dir = std::env::current_exe()
        .map_err(|e| format!("Failed to get exe path: {}", e))?;
    exe_dir.pop();
    Ok(exe_dir)
}

#[cfg(target_os = "windows")]
pub fn format_timestamp_for_folder(timestamp_ms: u128) -> String {
    use chrono::{DateTime, Local, TimeZone};
    let timestamp_secs = timestamp_ms as i64 / 1000;
    if let Some(utc) = DateTime::from_timestamp(timestamp_secs, 0) {
        let local_time = Local.from_utc_datetime(&utc.naive_utc());
        return local_time.format("%Y-%m-%d_%H-%M-%S").to_string();
    }
    format!("{}", timestamp_ms)
}
