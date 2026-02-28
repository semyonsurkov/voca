use tauri::{AppHandle, Emitter, Manager};
use tauri_plugin_global_shortcut::{Code, GlobalShortcutExt, Modifiers, Shortcut, ShortcutState};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, VIRTUAL_KEY, VK_CONTROL,
};

#[tauri::command]
fn greet(name: &str) -> String {
    format!("Hello, {}! You've been greeted from Rust!", name)
}

fn keyboard_input(vk: VIRTUAL_KEY, key_up: bool) -> INPUT {
    INPUT {
        r#type: INPUT_KEYBOARD,
        Anonymous: INPUT_0 {
            ki: KEYBDINPUT {
                wVk: vk,
                wScan: 0,
                dwFlags: if key_up { KEYEVENTF_KEYUP } else { Default::default() },
                time: 0,
                dwExtraInfo: 0,
            },
        },
    }
}

#[tauri::command]
fn paste_text_to_active_window(text: String) -> Result<(), String> {
    if text.trim().is_empty() {
        return Ok(());
    }

    // Копируем текст в буфер обмена
    let mut clipboard = arboard::Clipboard::new().map_err(|e| e.to_string())?;
    clipboard.set_text(text).map_err(|e| e.to_string())?;

    // Небольшая задержка, чтобы буфер обмена обновился
    std::thread::sleep(std::time::Duration::from_millis(50));

    // Отправляем Ctrl+V
    let inputs = [
        keyboard_input(VK_CONTROL, false),
        keyboard_input(VIRTUAL_KEY(0x56), false),
        keyboard_input(VIRTUAL_KEY(0x56), true),
        keyboard_input(VK_CONTROL, true),
    ];

    let sent = unsafe { SendInput(&inputs, std::mem::size_of::<INPUT>() as i32) };
    if sent != inputs.len() as u32 {
        return Err("Failed to send Ctrl+V to the active window".to_string());
    }

    Ok(())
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
    let alt_space = Shortcut::new(Some(Modifiers::ALT), Code::Space);

    tauri::Builder::default()
        .plugin(tauri_plugin_opener::init())
        .plugin(
            tauri_plugin_global_shortcut::Builder::new()
                .with_handler(move |app, _shortcut, event| {
                    match event.state() {
                        ShortcutState::Pressed => { let _ = app.emit("recording-start", ()); }
                        ShortcutState::Released => { let _ = app.emit("recording-stop", ()); }
                    }
                })
                .build(),
        )
        .setup(move |app| {
            app.global_shortcut().register(alt_space)?;
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            greet,
            paste_text_to_active_window,
            open_recording_window,
            close_recording_window,
            toggle_recording_window
        ])
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
