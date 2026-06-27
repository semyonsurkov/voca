use tauri::{AppHandle, Manager};

#[cfg(target_os = "windows")]
use windows::Win32::{
    System::{
        ProcessStatus::GetModuleFileNameExW,
        Threading::{GetCurrentProcessId, OpenProcess, PROCESS_QUERY_INFORMATION, PROCESS_VM_READ},
    },
    UI::WindowsAndMessaging::{GetForegroundWindow, GetWindowThreadProcessId},
};

#[tauri::command]
pub fn get_active_window_info() -> Result<String, String> {
    #[cfg(target_os = "windows")]
    {
        unsafe {
            let hwnd = GetForegroundWindow();
            if hwnd.is_invalid() {
                return Ok("unknown".to_string());
            }
            let mut process_id: u32 = 0;
            GetWindowThreadProcessId(hwnd, Some(&mut process_id));
            if process_id == 0 {
                return Ok("unknown".to_string());
            }
            let current_pid = GetCurrentProcessId();
            if process_id == current_pid {
                return Ok("voca".to_string());
            }
            let handle = OpenProcess(
                PROCESS_QUERY_INFORMATION | PROCESS_VM_READ,
                false,
                process_id,
            );
            if let Ok(h) = handle {
                let mut buffer = [0u16; 520];
                let len = GetModuleFileNameExW(Some(h), None, &mut buffer);
                if len > 0 {
                    return Ok(String::from_utf16_lossy(&buffer[..len as usize]));
                }
            }
        }
        Ok("unknown".to_string())
    }

    #[cfg(target_os = "macos")]
    {
        let output = std::process::Command::new("osascript")
            .arg("-e")
            .arg("tell application \"System Events\" to return name of first application process whose frontmost is true")
            .output()
            .map_err(|e| format!("Failed to get active window: {}", e))?;
        let name = String::from_utf8_lossy(&output.stdout).trim().to_string();
        Ok(if name.is_empty() { "unknown".to_string() } else { name })
    }

    #[cfg(not(any(target_os = "windows", target_os = "macos")))]
    Ok("unknown".to_string())
}

#[tauri::command]
pub async fn open_recording_window(app: AppHandle) -> Result<(), String> {
    let window = app
        .get_webview_window("recording")
        .ok_or("Recording window not found")?;
    window.show().map_err(|e| e.to_string())?;
    window.set_focus().map_err(|e| e.to_string())?;
    window.set_always_on_top(true).map_err(|e| e.to_string())?;
    Ok(())
}

#[tauri::command]
pub async fn close_recording_window(app: AppHandle) -> Result<(), String> {
    if let Some(window) = app.get_webview_window("recording") {
        window.hide().map_err(|e| e.to_string())?;
    }
    Ok(())
}

#[tauri::command]
pub async fn toggle_recording_window(app: AppHandle) -> Result<bool, String> {
    let window = app
        .get_webview_window("recording")
        .ok_or("Recording window not found")?;
    if window.is_visible().map_err(|e| e.to_string())? {
        window.hide().map_err(|e| e.to_string())?;
        Ok(false)
    } else {
        window.show().map_err(|e| e.to_string())?;
        window.set_focus().map_err(|e| e.to_string())?;
        window.set_always_on_top(true).map_err(|e| e.to_string())?;
        Ok(true)
    }
}
