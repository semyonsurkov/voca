use std::thread;

#[cfg(target_os = "windows")]
use windows::Win32::UI::Input::KeyboardAndMouse::{
    SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, VIRTUAL_KEY,
    VK_CONTROL, VK_RETURN,
};

#[cfg(target_os = "windows")]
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

const CLIPBOARD_SETTLE_MS: u64 = 50;
const PASTE_DELAY_MS: u64 = 50;
const ENTER_DELAY_MS: u64 = 100;
const RESTORE_DELAY_MS: u64 = 250;

#[tauri::command]
pub fn paste_text_to_active_window(text: String, auto_send: bool) -> Result<(), String> {
    if text.trim().is_empty() {
        return Ok(());
    }

    let mut clipboard = arboard::Clipboard::new().map_err(|e| e.to_string())?;
    let original_clipboard = clipboard.get_text().ok();

    clipboard.set_text(&text).map_err(|e| e.to_string())?;
    thread::sleep(std::time::Duration::from_millis(CLIPBOARD_SETTLE_MS));

    #[cfg(target_os = "windows")]
    {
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
        if auto_send {
            thread::sleep(std::time::Duration::from_millis(ENTER_DELAY_MS));
            let enter_inputs = [
                keyboard_input(VK_RETURN, false),
                keyboard_input(VK_RETURN, true),
            ];
            let sent = unsafe { SendInput(&enter_inputs, std::mem::size_of::<INPUT>() as i32) };
            if sent != enter_inputs.len() as u32 {
                return Err("Failed to send Enter to the active window".to_string());
            }
        }
    }

    #[cfg(target_os = "macos")]
    {
        thread::sleep(std::time::Duration::from_millis(PASTE_DELAY_MS));
        let _ = std::process::Command::new("osascript")
            .arg("-e")
            .arg("tell application \"System Events\" to keystroke \"v\" using command down")
            .output();
        if auto_send {
            thread::sleep(std::time::Duration::from_millis(ENTER_DELAY_MS));
            let _ = std::process::Command::new("osascript")
                .arg("-e")
                .arg("tell application \"System Events\" to key code 36")
                .output();
        }
    }

    if let Some(original) = original_clipboard {
        let pasted = text.clone();
        thread::spawn(move || {
            thread::sleep(std::time::Duration::from_millis(RESTORE_DELAY_MS));
            let Ok(mut cb) = arboard::Clipboard::new() else { return };
            let Ok(current) = cb.get_text() else { return };
            if current == pasted {
                let _ = cb.set_text(&original);
            }
        });
    }

    Ok(())
}
