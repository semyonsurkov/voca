use std::collections::HashSet;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use rdev::Key;
use tauri::State;

#[derive(Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct RecordingHotkeyConfig {
    pub keys: Vec<String>,
    pub display: String,
}

impl Default for RecordingHotkeyConfig {
    fn default() -> Self {
        Self {
            keys: vec!["Ctrl".to_string(), "Win".to_string()],
            display: "Ctrl + Win".to_string(),
        }
    }
}

pub struct HotkeyRuntime {
    pub config: Mutex<RecordingHotkeyConfig>,
    pub pressed_keys: Mutex<HashSet<String>>,
    pub capture_active: AtomicBool,
}

impl Default for HotkeyRuntime {
    fn default() -> Self {
        Self {
            config: Mutex::new(RecordingHotkeyConfig::default()),
            pressed_keys: Mutex::new(HashSet::new()),
            capture_active: AtomicBool::new(false),
        }
    }
}

fn normalize_hotkey_token(value: &str) -> Option<String> {
    let trimmed = value.trim();
    if trimmed.is_empty() {
        return None;
    }
    let lowered = trimmed.to_ascii_lowercase();
    let normalized = match lowered.as_str() {
        "control" | "ctrl" => "Ctrl".to_string(),
        "alt" | "altgr" => "Alt".to_string(),
        "shift" => "Shift".to_string(),
        "meta" | "win" | "super" | "os" | "process" => "Win".to_string(),
        " " | "space" | "spacebar" => "Space".to_string(),
        "enter" | "return" => "Enter".to_string(),
        "escape" | "esc" => "Escape".to_string(),
        "tab" => "Tab".to_string(),
        "backspace" => "Backspace".to_string(),
        "delete" | "del" => "Delete".to_string(),
        "insert" | "ins" => "Insert".to_string(),
        "home" => "Home".to_string(),
        "end" => "End".to_string(),
        "pageup" => "PageUp".to_string(),
        "pagedown" => "PageDown".to_string(),
        "arrowup" | "up" => "ArrowUp".to_string(),
        "arrowdown" | "down" => "ArrowDown".to_string(),
        "arrowleft" | "left" => "ArrowLeft".to_string(),
        "arrowright" | "right" => "ArrowRight".to_string(),
        _ => {
            if trimmed.chars().count() == 1 {
                let ch = trimmed.chars().next()?;
                if ch.is_ascii_alphabetic() {
                    ch.to_ascii_uppercase().to_string()
                } else if ch.is_ascii_digit() {
                    ch.to_string()
                } else {
                    return None;
                }
            } else if let Some(stripped) = trimmed
                .strip_prefix('F')
                .or_else(|| trimmed.strip_prefix('f'))
            {
                let index = stripped.parse::<u8>().ok()?;
                if (1..=12).contains(&index) {
                    format!("F{}", index)
                } else {
                    return None;
                }
            } else {
                return None;
            }
        }
    };
    Some(normalized)
}

fn is_modifier(value: &str) -> bool {
    matches!(value, "Ctrl" | "Alt" | "Shift" | "Win")
}

fn modifier_priority(value: &str) -> usize {
    match value {
        "Ctrl" => 0,
        "Alt" => 1,
        "Shift" => 2,
        "Win" => 3,
        _ => 4,
    }
}

pub fn normalize_hotkey_keys<I, S>(keys: I) -> Vec<String>
where
    I: IntoIterator<Item = S>,
    S: AsRef<str>,
{
    let mut seen = HashSet::new();
    let mut modifiers = Vec::new();
    let mut primary_keys = Vec::new();

    for key in keys {
        let Some(normalized) = normalize_hotkey_token(key.as_ref()) else { continue };
        if !seen.insert(normalized.clone()) { continue }
        if is_modifier(&normalized) {
            modifiers.push(normalized);
        } else {
            primary_keys.push(normalized);
        }
    }

    modifiers.sort_by_key(|k| modifier_priority(k));

    if primary_keys.len() > 1 {
        let last = primary_keys.last().cloned().unwrap();
        [modifiers, vec![last]].concat()
    } else {
        [modifiers, primary_keys].concat()
    }
}

pub fn sanitize_recording_hotkey(config: RecordingHotkeyConfig) -> RecordingHotkeyConfig {
    let keys = normalize_hotkey_keys(config.keys);
    if keys.is_empty() {
        return RecordingHotkeyConfig::default();
    }
    RecordingHotkeyConfig {
        display: keys.join(" + "),
        keys,
    }
}

pub fn normalize_rdev_key(key: Key, event_name: Option<&str>) -> Option<String> {
    let mapped = match key {
        Key::ControlLeft | Key::ControlRight => Some("Ctrl"),
        Key::ShiftLeft | Key::ShiftRight => Some("Shift"),
        Key::MetaLeft | Key::MetaRight => Some("Win"),
        Key::Alt | Key::AltGr => Some("Alt"),
        Key::Space => Some("Space"),
        Key::Return => Some("Enter"),
        Key::Escape => Some("Escape"),
        Key::Tab => Some("Tab"),
        Key::Backspace => Some("Backspace"),
        Key::Delete => Some("Delete"),
        Key::Insert => Some("Insert"),
        Key::Home => Some("Home"),
        Key::End => Some("End"),
        Key::PageUp => Some("PageUp"),
        Key::PageDown => Some("PageDown"),
        Key::UpArrow => Some("ArrowUp"),
        Key::DownArrow => Some("ArrowDown"),
        Key::LeftArrow => Some("ArrowLeft"),
        Key::RightArrow => Some("ArrowRight"),
        Key::F1 => Some("F1"),
        Key::F2 => Some("F2"),
        Key::F3 => Some("F3"),
        Key::F4 => Some("F4"),
        Key::F5 => Some("F5"),
        Key::F6 => Some("F6"),
        Key::F7 => Some("F7"),
        Key::F8 => Some("F8"),
        Key::F9 => Some("F9"),
        Key::F10 => Some("F10"),
        Key::F11 => Some("F11"),
        Key::F12 => Some("F12"),
        _ => None,
    };
    mapped
        .map(str::to_string)
        .or_else(|| event_name.and_then(normalize_hotkey_token))
}

#[tauri::command]
pub fn set_recording_hotkey(
    config: RecordingHotkeyConfig,
    runtime: State<'_, Arc<HotkeyRuntime>>,
) -> Result<RecordingHotkeyConfig, String> {
    let normalized = sanitize_recording_hotkey(config);
    {
        let mut current = runtime.config.lock()
            .map_err(|_| "Failed to update hotkey config".to_string())?;
        *current = normalized.clone();
    }
    if let Ok(mut pressed_keys) = runtime.pressed_keys.lock() {
        pressed_keys.clear();
    }
    Ok(normalized)
}

#[tauri::command]
pub fn set_hotkey_capture_state(
    enabled: bool,
    runtime: State<'_, Arc<HotkeyRuntime>>,
) -> Result<(), String> {
    runtime.capture_active.store(enabled, Ordering::SeqCst);
    if enabled {
        if let Ok(mut pressed_keys) = runtime.pressed_keys.lock() {
            pressed_keys.clear();
        }
    }
    Ok(())
}
