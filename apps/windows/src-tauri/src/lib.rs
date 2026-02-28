use tauri::{AppHandle, Manager};

// Learn more about Tauri commands at https://tauri.app/develop/calling-rust/
#[tauri::command]
fn greet(name: &str) -> String {
    format!("Hello, {}! You've been greeted from Rust!", name)
}

/// Открыть окно записи поверх всех окон
#[tauri::command]
async fn open_recording_window(app: AppHandle) -> Result<(), String> {
    if let Some(recording_window) = app.get_webview_window("recording") {
        recording_window.show().map_err(|e| e.to_string())?;
        recording_window.set_focus().map_err(|e| e.to_string())?;
        recording_window.set_always_on_top(true).map_err(|e| e.to_string())?;
    } else {
        return Err("Recording window not found".to_string());
    }
    Ok(())
}

/// Закрыть окно записи
#[tauri::command]
async fn close_recording_window(app: AppHandle) -> Result<(), String> {
    if let Some(recording_window) = app.get_webview_window("recording") {
        recording_window.hide().map_err(|e| e.to_string())?;
    }
    Ok(())
}

/// Переключить видимость окна записи
#[tauri::command]
async fn toggle_recording_window(app: AppHandle) -> Result<bool, String> {
    if let Some(recording_window) = app.get_webview_window("recording") {
        if recording_window.is_visible().map_err(|e| e.to_string())? {
            recording_window.hide().map_err(|e| e.to_string())?;
            Ok(false)
        } else {
            recording_window.show().map_err(|e| e.to_string())?;
            recording_window.set_focus().map_err(|e| e.to_string())?;
            recording_window.set_always_on_top(true).map_err(|e| e.to_string())?;
            Ok(true)
        }
    } else {
        Err("Recording window not found".to_string())
    }
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_opener::init())
        .invoke_handler(tauri::generate_handler![
            greet,
            open_recording_window,
            close_recording_window,
            toggle_recording_window
        ])
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
