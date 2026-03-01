use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread;

use rdev::{Event, EventType, Key, listen};
use tauri::{AppHandle, Emitter, Manager};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, VIRTUAL_KEY, VK_CONTROL, VK_RETURN,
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
fn paste_text_to_active_window(text: String, auto_send: bool) -> Result<(), String> {
    if text.trim().is_empty() {
        return Ok(());
    }

    // Копируем текст в буфер обмена
    let mut clipboard = arboard::Clipboard::new().map_err(|e| e.to_string())?;
    clipboard.set_text(&text).map_err(|e| e.to_string())?;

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

    // Если включен auto_send, ждем немного и нажимаем Enter
    if auto_send {
        std::thread::sleep(std::time::Duration::from_millis(100));

        let enter_inputs = [
            keyboard_input(VK_RETURN, false),
            keyboard_input(VK_RETURN, true),
        ];

        let enter_sent = unsafe { SendInput(&enter_inputs, std::mem::size_of::<INPUT>() as i32) };
        if enter_sent != enter_inputs.len() as u32 {
            return Err("Failed to send Enter to the active window".to_string());
        }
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
    tauri::Builder::default()
        .plugin(tauri_plugin_opener::init())
        .setup(move |app| {
            // Инициализация глобального хука на Ctrl+Win
            let app_handle = app.handle().clone();
            let ctrl_pressed = Arc::new(AtomicBool::new(false));
            let win_pressed = Arc::new(AtomicBool::new(false));
            let recording_active = Arc::new(AtomicBool::new(false));

            let ctrl_pressed_clone = ctrl_pressed.clone();
            let win_pressed_clone = win_pressed.clone();
            let recording_active_clone = recording_active.clone();

            thread::spawn(move || {
                if let Err(error) = listen(move |event| {
                    match event.event_type {
                        EventType::KeyPress(key) => {
                            match key {
                                Key::ControlLeft | Key::ControlRight => {
                                    ctrl_pressed_clone.store(true, Ordering::SeqCst);
                                    let win_is_pressed = win_pressed_clone.load(Ordering::SeqCst);
                                    let is_recording = recording_active_clone.load(Ordering::SeqCst);

                                    if win_is_pressed && !is_recording {
                                        println!("Ctrl+Win PRESSED - starting recording");
                                        recording_active_clone.store(true, Ordering::SeqCst);
                                        let _ = app_handle.emit("recording-start", ());
                                    }
                                }
                                Key::MetaLeft | Key::MetaRight => {
                                    win_pressed_clone.store(true, Ordering::SeqCst);
                                    let ctrl_is_pressed = ctrl_pressed_clone.load(Ordering::SeqCst);
                                    let is_recording = recording_active_clone.load(Ordering::SeqCst);

                                    if ctrl_is_pressed && !is_recording {
                                        println!("Ctrl+Win PRESSED - starting recording");
                                        recording_active_clone.store(true, Ordering::SeqCst);
                                        let _ = app_handle.emit("recording-start", ());
                                    }
                                }
                                _ => {}
                            }
                        }
                        EventType::KeyRelease(key) => {
                            match key {
                                Key::ControlLeft | Key::ControlRight => {
                                    ctrl_pressed_clone.store(false, Ordering::SeqCst);
                                    let is_recording = recording_active_clone.load(Ordering::SeqCst);
                                    if is_recording {
                                        println!("Ctrl RELEASED - stopping recording");
                                        recording_active_clone.store(false, Ordering::SeqCst);
                                        win_pressed_clone.store(false, Ordering::SeqCst);
                                        let _ = app_handle.emit("recording-stop", ());
                                    }
                                }
                                Key::MetaLeft | Key::MetaRight => {
                                    win_pressed_clone.store(false, Ordering::SeqCst);
                                    let is_recording = recording_active_clone.load(Ordering::SeqCst);
                                    if is_recording {
                                        println!("Win RELEASED - stopping recording");
                                        recording_active_clone.store(false, Ordering::SeqCst);
                                        ctrl_pressed_clone.store(false, Ordering::SeqCst);
                                        let _ = app_handle.emit("recording-stop", ());
                                    }
                                }
                                _ => {}
                            }
                        }
                        _ => {}
                    }
                }) {
                    eprintln!("Error: {:?}", error);
                }
            });

            println!("Ctrl+Win global hook initialized!");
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
