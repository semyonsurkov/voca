mod database;

use std::collections::HashSet;
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{Arc, Mutex};
use std::thread;
use std::path::Path;
use std::path::PathBuf;
use std::process::Command;
use std::io::Write;

#[cfg(target_os = "windows")]
use std::os::windows::process::CommandExt;

use rdev::{EventType, Key, listen};
use tauri::{AppHandle, Emitter, Manager, State, WindowEvent};
use windows::core::PCSTR;
use windows::Win32::Foundation::RPC_E_CHANGED_MODE;
use windows::Win32::Media::Audio::{
    PlaySoundA, IMMDeviceEnumerator, MMDeviceEnumerator, SND_MEMORY, SND_NODEFAULT, eMultimedia, eRender,
};
use windows::Win32::Media::Audio::Endpoints::{IAudioEndpointVolume, IAudioMeterInformation};
use windows::Win32::System::Com::{
    CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_ALL, COINIT_APARTMENTTHREADED,
};
use windows::Win32::UI::Input::KeyboardAndMouse::{
    SendInput, INPUT, INPUT_0, INPUT_KEYBOARD, KEYBDINPUT, KEYEVENTF_KEYUP, VIRTUAL_KEY, VK_CONTROL, VK_RETURN,
};
use windows::Win32::UI::WindowsAndMessaging::{GetForegroundWindow, GetWindowThreadProcessId};
use windows::Win32::System::Threading::{GetCurrentProcessId, OpenProcess, PROCESS_QUERY_INFORMATION, PROCESS_VM_READ};
use windows::Win32::System::ProcessStatus::GetModuleFileNameExW;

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

fn configure_hidden_command(command: &mut Command) {
    #[cfg(target_os = "windows")]
    {
        const CREATE_NO_WINDOW: u32 = 0x0800_0000;
        command.creation_flags(CREATE_NO_WINDOW);
    }
}

#[derive(Clone, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct RecordingHotkeyConfig {
    keys: Vec<String>,
    display: String,
}

impl Default for RecordingHotkeyConfig {
    fn default() -> Self {
        Self {
            keys: vec!["Ctrl".to_string(), "Win".to_string()],
            display: "Ctrl + Win".to_string(),
        }
    }
}

struct HotkeyRuntime {
    config: Mutex<RecordingHotkeyConfig>,
    pressed_keys: Mutex<HashSet<String>>,
    capture_active: AtomicBool,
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

#[derive(Default)]
struct AudioDuckingRuntime {
    state: Mutex<AudioDuckingSnapshot>,
}

#[derive(Clone, Default, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct AudioDuckingSnapshot {
    active: bool,
    original_volume: Option<f32>,
}

fn with_default_audio_endpoint_volume<T>(
    operation: impl FnOnce(&IAudioEndpointVolume) -> Result<T, String>,
) -> Result<T, String> {
    let init_result = unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) };
    let should_uninitialize = init_result.is_ok();

    if !should_uninitialize && init_result != RPC_E_CHANGED_MODE {
        return Err(format!("Failed to initialize COM for audio control: {}", init_result));
    }

    let result = (|| {
        let enumerator: IMMDeviceEnumerator = unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL) }
            .map_err(|error| format!("Failed to create audio device enumerator: {}", error))?;
        let device = unsafe { enumerator.GetDefaultAudioEndpoint(eRender, eMultimedia) }
            .map_err(|error| format!("Failed to get default audio endpoint: {}", error))?;
        let endpoint: IAudioEndpointVolume = unsafe { device.Activate(CLSCTX_ALL, None) }
            .map_err(|error| format!("Failed to activate audio endpoint volume: {}", error))?;

        operation(&endpoint)
    })();

    if should_uninitialize {
        unsafe { CoUninitialize() };
    }

    result
}

fn get_audio_ducking_state_path() -> Result<PathBuf, String> {
    Ok(get_data_dir()?.join("audio_ducking_state.json"))
}

fn persist_audio_ducking_state(snapshot: &AudioDuckingSnapshot) -> Result<(), String> {
    let path = get_audio_ducking_state_path()?;
    let payload = serde_json::to_string(snapshot)
        .map_err(|error| format!("Failed to serialize audio ducking state: {}", error))?;

    std::fs::write(path, payload)
        .map_err(|error| format!("Failed to persist audio ducking state: {}", error))
}

fn clear_audio_ducking_state_file() {
    if let Ok(path) = get_audio_ducking_state_path() {
        let _ = std::fs::remove_file(path);
    }
}

fn read_persisted_audio_ducking_state() -> Option<AudioDuckingSnapshot> {
    let path = get_audio_ducking_state_path().ok()?;
    let content = std::fs::read_to_string(path).ok()?;
    serde_json::from_str::<AudioDuckingSnapshot>(&content).ok()
}

fn restore_audio_ducking_volume(target_volume: f32) -> Result<(), String> {
    with_default_audio_endpoint_volume(|endpoint| unsafe {
        endpoint
            .SetMasterVolumeLevelScalar(target_volume, std::ptr::null())
            .map_err(|error| format!("Failed to restore audio volume: {}", error))
    })
}

fn is_audio_playback_active() -> Result<bool, String> {
    let init_result = unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) };
    let should_uninitialize = init_result.is_ok();

    if !should_uninitialize && init_result != RPC_E_CHANGED_MODE {
        return Err(format!("Failed to initialize COM for audio meter: {}", init_result));
    }

    let result = (|| {
        let enumerator: IMMDeviceEnumerator = unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL) }
            .map_err(|error| format!("Failed to create audio device enumerator: {}", error))?;
        let device = unsafe { enumerator.GetDefaultAudioEndpoint(eRender, eMultimedia) }
            .map_err(|error| format!("Failed to get default audio endpoint: {}", error))?;
        let meter: IAudioMeterInformation = unsafe { device.Activate(CLSCTX_ALL, None) }
            .map_err(|error| format!("Failed to activate audio meter: {}", error))?;
        let peak = unsafe {
            meter
                .GetPeakValue()
                .map_err(|error| format!("Failed to read audio peak meter: {}", error))?
        };

        Ok(peak > 0.015)
    })();

    if should_uninitialize {
        unsafe { CoUninitialize() };
    }

    result
}

fn recover_audio_ducking_state_on_startup() {
    let Some(state) = read_persisted_audio_ducking_state() else {
        return;
    };

    if !state.active {
        clear_audio_ducking_state_file();
        return;
    }

    if let Some(original_volume) = state.original_volume {
        if let Err(error) = restore_audio_ducking_volume(original_volume) {
            eprintln!("Failed to recover audio volume on startup: {}", error);
            return;
        }
    }

    clear_audio_ducking_state_file();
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

fn is_modifier_hotkey_token(value: &str) -> bool {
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

fn normalize_hotkey_keys<I, S>(keys: I) -> Vec<String>
where
    I: IntoIterator<Item = S>,
    S: AsRef<str>,
{
    let mut seen = HashSet::new();
    let mut modifiers = Vec::new();
    let mut primary_keys = Vec::new();

    for key in keys {
        let Some(normalized) = normalize_hotkey_token(key.as_ref()) else {
            continue;
        };

        if !seen.insert(normalized.clone()) {
            continue;
        }

        if is_modifier_hotkey_token(&normalized) {
            modifiers.push(normalized);
        } else {
            primary_keys.push(normalized);
        }
    }

    modifiers.sort_by_key(|value| modifier_priority(value));

    if primary_keys.len() > 1 {
        if let Some(last_key) = primary_keys.pop() {
            modifiers.push(last_key);
        }
        return modifiers;
    }

    modifiers.extend(primary_keys);
    modifiers
}

fn sanitize_recording_hotkey(config: RecordingHotkeyConfig) -> RecordingHotkeyConfig {
    let keys = normalize_hotkey_keys(&config.keys);

    if keys.is_empty() {
        return RecordingHotkeyConfig::default();
    }

    RecordingHotkeyConfig {
        display: keys.join(" + "),
        keys,
    }
}

fn normalize_rdev_key(key: Key, event_name: Option<&str>) -> Option<String> {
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
fn set_recording_hotkey(
    config: RecordingHotkeyConfig,
    runtime: State<'_, Arc<HotkeyRuntime>>,
) -> Result<RecordingHotkeyConfig, String> {
    let normalized = sanitize_recording_hotkey(config);

    {
        let mut current_config = runtime
            .config
            .lock()
            .map_err(|_| "Failed to update hotkey config".to_string())?;
        *current_config = normalized.clone();
    }

    if let Ok(mut pressed_keys) = runtime.pressed_keys.lock() {
        pressed_keys.clear();
    }

    Ok(normalized)
}

#[tauri::command]
fn set_hotkey_capture_state(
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

#[tauri::command]
fn paste_text_to_active_window(text: String, auto_send: bool) -> Result<(), String> {
    if text.trim().is_empty() {
        return Ok(());
    }

    // Сохраняем текущий буфер обмена пользователя
    let mut clipboard = arboard::Clipboard::new().map_err(|e| e.to_string())?;
    let original_clipboard = clipboard.get_text().ok();

    // Устанавливаем наш текст для вставки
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

    // SendInput только ставит Ctrl+V в очередь ввода.
    // Если восстановить буфер немедленно, целевое приложение может прочитать уже старое значение
    // и вставка "пропадет". Поэтому восстанавливаем буфер чуть позже и только если
    // пользователь не успел скопировать что-то новое.
    if let Some(original_text) = original_clipboard {
        let pasted_text = text.clone();
        thread::spawn(move || {
            thread::sleep(std::time::Duration::from_millis(250));

            let Ok(mut clipboard) = arboard::Clipboard::new() else {
                return;
            };

            let Ok(current_text) = clipboard.get_text() else {
                return;
            };

            if current_text == pasted_text {
                let _ = clipboard.set_text(&original_text);
            }
        });
    }

    Ok(())
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "lowercase")]
enum RecordingFeedbackSound {
    Start,
    Stop,
}

#[tauri::command]
fn play_recording_feedback(sound: RecordingFeedbackSound) -> Result<(), String> {
    thread::spawn(move || {
        let pattern: &[(f32, u32, f32, u32)] = match sound {
            // Мягкий короткий восходящий старт, но чуть заметнее на фоне рабочего аудио.
            RecordingFeedbackSound::Start => &[(440.0, 24, 0.058, 6), (590.0, 42, 0.046, 0)],
            // Более глухой и тёплый нисходящий стоп.
            RecordingFeedbackSound::Stop => &[(360.0, 24, 0.038, 6), (285.0, 48, 0.03, 0)],
        };

        let wav = build_feedback_wav(pattern);
        let flags = SND_MEMORY | SND_NODEFAULT;
        let played = unsafe { PlaySoundA(PCSTR(wav.as_ptr()), None, flags) };

        if !played.as_bool() {
            eprintln!("Failed to play recording feedback sound");
        }
    });

    Ok(())
}

#[tauri::command]
fn begin_audio_ducking(runtime: State<'_, AudioDuckingRuntime>) -> Result<(), String> {
    {
        let state = runtime
            .state
            .lock()
            .map_err(|_| "Failed to lock audio ducking state".to_string())?;

        if state.active {
            return Ok(());
        }
    }

    if !is_audio_playback_active()? {
        return Ok(());
    }

    let mut state = runtime
        .state
        .lock()
        .map_err(|_| "Failed to lock audio ducking state".to_string())?;

    if state.active {
        return Ok(());
    }

    let original_volume = with_default_audio_endpoint_volume(|endpoint| unsafe {
        endpoint
            .GetMasterVolumeLevelScalar()
            .map_err(|error| format!("Failed to read system volume: {}", error))
    })?;

    let ducked_volume = if original_volume <= 0.06 {
        original_volume
    } else {
        (original_volume * 0.22).max(0.03).min(original_volume)
    };

    with_default_audio_endpoint_volume(|endpoint| unsafe {
        endpoint
            .SetMasterVolumeLevelScalar(ducked_volume, std::ptr::null())
            .map_err(|error| format!("Failed to lower system volume: {}", error))
    })?;

    state.active = true;
    state.original_volume = Some(original_volume);
    persist_audio_ducking_state(&state.clone())?;

    Ok(())
}

#[tauri::command]
fn end_audio_ducking(runtime: State<'_, AudioDuckingRuntime>) -> Result<(), String> {
    let mut state = runtime
        .state
        .lock()
        .map_err(|_| "Failed to lock audio ducking state".to_string())?;

    let restore_volume = if state.active {
        state.original_volume
    } else {
        read_persisted_audio_ducking_state().and_then(|snapshot| snapshot.original_volume)
    };

    let Some(original_volume) = restore_volume else {
        clear_audio_ducking_state_file();
        return Ok(());
    };

    restore_audio_ducking_volume(original_volume)?;

    state.active = false;
    state.original_volume = None;
    clear_audio_ducking_state_file();

    Ok(())
}

fn build_feedback_wav(pattern: &[(f32, u32, f32, u32)]) -> Vec<u8> {
    const SAMPLE_RATE: u32 = 22_050;

    let total_samples: usize = pattern
        .iter()
        .map(|(_, duration_ms, _, pause_after_ms)| {
            let tone_samples = ((*duration_ms as u64) * SAMPLE_RATE as u64 / 1000) as usize;
            let pause_samples = ((*pause_after_ms as u64) * SAMPLE_RATE as u64 / 1000) as usize;
            tone_samples + pause_samples
        })
        .sum();

    let mut samples = Vec::with_capacity(total_samples);

    for (frequency, duration_ms, amplitude, pause_after_ms) in pattern {
        let tone_samples = ((*duration_ms as u64) * SAMPLE_RATE as u64 / 1000) as usize;
        let attack_samples = ((tone_samples as f32) * 0.18).max(1.0) as usize;
        let release_samples = ((tone_samples as f32) * 0.28).max(1.0) as usize;

        for index in 0..tone_samples {
            let t = index as f32 / SAMPLE_RATE as f32;
            let phase = 2.0 * std::f32::consts::PI * *frequency * t;

            let attack = if index < attack_samples {
                index as f32 / attack_samples as f32
            } else {
                1.0
            };

            let release = if index + release_samples >= tone_samples {
                (tone_samples.saturating_sub(index)) as f32 / release_samples as f32
            } else {
                1.0
            };

            let envelope = attack.min(release).clamp(0.0, 1.0);
            let value = phase.sin() * *amplitude * envelope;
            let pcm = (value * i16::MAX as f32) as i16;
            samples.push(pcm);
        }

        let pause_samples = ((*pause_after_ms as u64) * SAMPLE_RATE as u64 / 1000) as usize;
        samples.extend(std::iter::repeat_n(0_i16, pause_samples));
    }

    let data_size = (samples.len() * std::mem::size_of::<i16>()) as u32;
    let mut wav = Vec::with_capacity(44 + data_size as usize);

    wav.extend_from_slice(b"RIFF");
    wav.extend_from_slice(&(36 + data_size).to_le_bytes());
    wav.extend_from_slice(b"WAVE");
    wav.extend_from_slice(b"fmt ");
    wav.extend_from_slice(&16_u32.to_le_bytes());
    wav.extend_from_slice(&1_u16.to_le_bytes());
    wav.extend_from_slice(&1_u16.to_le_bytes());
    wav.extend_from_slice(&SAMPLE_RATE.to_le_bytes());
    wav.extend_from_slice(&(SAMPLE_RATE * 2).to_le_bytes());
    wav.extend_from_slice(&2_u16.to_le_bytes());
    wav.extend_from_slice(&16_u16.to_le_bytes());
    wav.extend_from_slice(b"data");
    wav.extend_from_slice(&data_size.to_le_bytes());

    for sample in samples {
        wav.extend_from_slice(&sample.to_le_bytes());
    }

    wav
}

/// Получить информацию об активном окне (имя приложения)
#[tauri::command]
fn get_active_window_info() -> Result<String, String> {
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

        // Не получаем info для нашего собственного процесса
        let current_pid = GetCurrentProcessId();
        if process_id == current_pid {
            return Ok("voca".to_string());
        }

        // Открываем процесс для получения пути к exe
        let handle = OpenProcess(PROCESS_QUERY_INFORMATION | PROCESS_VM_READ, false, process_id);

        if let Ok(h) = handle {
            let mut buffer = [0u16; 520]; // MAX_PATH + некоторое пространство
            let len = GetModuleFileNameExW(Some(h), None, &mut buffer);

            if len > 0 {
                let path = String::from_utf16_lossy(&buffer[..len as usize]);
                return Ok(path);
            }
        }
    }

    Ok("unknown".to_string())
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

/// Получить путь к директории данных приложения
pub fn get_data_dir() -> Result<PathBuf, String> {
    let data_dir = dirs::data_local_dir()
        .ok_or("Failed to get data directory")?;
    let voca_dir = data_dir.join("voca");

    // Создаем директорию если её нет
    std::fs::create_dir_all(&voca_dir)
        .map_err(|e| format!("Failed to create voca directory: {}", e))?;

    Ok(voca_dir)
}

/// Получить путь к директории с моделями
fn get_models_dir() -> Result<PathBuf, String> {
    let voca_dir = get_data_dir()?;
    let models_dir = voca_dir.join("models");

    // Создаем директорию если её нет
    std::fs::create_dir_all(&models_dir)
        .map_err(|e| format!("Failed to create models directory: {}", e))?;

    Ok(models_dir)
}

/// Получить путь к директории с транскрипциями
fn get_transcripts_dir() -> Result<PathBuf, String> {
    let voca_dir = get_data_dir()?;
    let transcripts_dir = voca_dir.join("transcripts");

    std::fs::create_dir_all(&transcripts_dir)
        .map_err(|e| format!("Failed to create transcripts directory: {}", e))?;

    Ok(transcripts_dir)
}

/// Форматировать timestamp в читаемую дату для имени папки
/// Использует московское время (UTC+3)
fn format_timestamp_for_folder(timestamp_ms: u128) -> String {
    use chrono::DateTime;
    use chrono_tz::Europe::Moscow;

    let timestamp_secs = timestamp_ms as i64 / 1000;
    if let Some(datetime) = DateTime::from_timestamp(timestamp_secs, 0) {
        let moscow_time: DateTime<chrono_tz::Tz> = datetime.with_timezone(&Moscow);
        return moscow_time.format("%Y-%m-%d_%H-%M-%S").to_string();
    }
    // Fallback: просто timestamp
    format!("{}", timestamp_ms)
}

/// Метаданные транскрипции для сохранения
#[derive(serde::Serialize, serde::Deserialize)]
struct TranscriptMetadata {
    id: String,
    transcript: String,
    word_count: u32,
    character_count: u32,
    duration_seconds: u32,
    transcription_mode: String,
    recognition_language: Option<String>,
    target_app: Option<String>,
    created_at: String,
}

/// Сохранить транскрипцию с аудио в файл
#[tauri::command]
async fn save_transcript_with_audio(
    _transcript: String,
    audio_data: Vec<u8>,
    metadata: TranscriptMetadata,
) -> Result<String, String> {
    let transcripts_dir = get_transcripts_dir()?;
    let transcript_dir = transcripts_dir.join(&metadata.id);

    // Создаём директорию для этой транскрипции
    std::fs::create_dir_all(&transcript_dir)
        .map_err(|e| format!("Failed to create transcript directory: {}", e))?;

    // Сохраняем аудио файл
    let audio_path = transcript_dir.join("audio.wav");
    std::fs::write(&audio_path, audio_data)
        .map_err(|e| format!("Failed to write audio file: {}", e))?;

    // Сохраняем метаданные в JSON
    let metadata_json = serde_json::to_string_pretty(&metadata)
        .map_err(|e| format!("Failed to serialize metadata: {}", e))?;
    let metadata_path = transcript_dir.join("metadata.json");
    std::fs::write(&metadata_path, metadata_json)
        .map_err(|e| format!("Failed to write metadata file: {}", e))?;

    println!("✅ Saved transcript with audio to: {:?}", transcript_dir);

    Ok(transcript_dir.to_string_lossy().to_string())
}

/// Удалить транскрипцию по ID
#[tauri::command]
async fn delete_transcript(id: String) -> Result<bool, String> {
    let transcripts_dir = get_transcripts_dir()?;
    let transcript_dir = transcripts_dir.join(&id);

    if transcript_dir.exists() {
        std::fs::remove_dir_all(&transcript_dir)
            .map_err(|e| format!("Failed to delete transcript directory: {}", e))?;
        println!("🗑️ Deleted transcript: {}", id);
        Ok(true)
    } else {
        Ok(false) // Директория не существует
    }
}

/// Открыть папку с транскрипциями в проводнике
#[tauri::command]
async fn open_transcripts_folder() -> Result<(), String> {
    let transcripts_dir = get_transcripts_dir()?;

    #[cfg(target_os = "windows")]
    {
        std::process::Command::new("explorer")
            .arg(transcripts_dir)
            .spawn()
            .map_err(|e| format!("Failed to open folder: {}", e))?;
    }

    #[cfg(not(target_os = "windows"))]
    {
        // Для macOS и Linux используем open
        std::process::Command::new("open")
            .arg(transcripts_dir)
            .spawn()
            .map_err(|e| format!("Failed to open folder: {}", e))?;
    }

    Ok(())
}

/// Открыть папку конкретной транскрипции в проводнике
#[tauri::command]
async fn open_transcript_folder(id: String) -> Result<(), String> {
    let transcripts_dir = get_transcripts_dir()?;
    let transcript_dir = transcripts_dir.join(&id);

    if !transcript_dir.exists() {
        return Err("Transcript folder not found".to_string());
    }

    #[cfg(target_os = "windows")]
    {
        std::process::Command::new("explorer")
            .arg(&transcript_dir)
            .spawn()
            .map_err(|e| format!("Failed to open folder: {}", e))?;
    }

    #[cfg(not(target_os = "windows"))]
    {
        std::process::Command::new("open")
            .arg(&transcript_dir)
            .spawn()
            .map_err(|e| format!("Failed to open folder: {}", e))?;
    }

    Ok(())
}

/// Проверить существование папки конкретной транскрипции
#[tauri::command]
async fn check_transcript_folder_exists(id: String) -> Result<bool, String> {
    let transcripts_dir = get_transcripts_dir()?;
    let transcript_dir = transcripts_dir.join(&id);

    Ok(transcript_dir.exists())
}

/// Получить список ID всех существующих папок транскрипций
#[tauri::command]
async fn get_existing_transcript_ids() -> Result<Vec<String>, String> {
    let transcripts_dir = get_transcripts_dir()?;
    let mut ids = Vec::new();

    if let Ok(entries) = std::fs::read_dir(&transcripts_dir) {
        for entry in entries.flatten() {
            if let Ok(name) = entry.file_name().into_string() {
                if entry.path().is_dir() {
                    ids.push(name);
                }
            }
        }
    }

    Ok(ids)
}

/// Получить путь к файлу модели
fn get_model_path(model_name: &str) -> Result<PathBuf, String> {
    let models_dir = get_models_dir()?;
    let filename = format!("ggml-{}.bin", model_name);
    Ok(models_dir.join(filename))
}

fn cleanup_transcription_output_files(output_base: &Path) {
    let _ = std::fs::remove_file(output_base);

    for extension in ["txt", "json", "srt", "vtt", "lrc", "csv", "wts"] {
        let _ = std::fs::remove_file(output_base.with_extension(extension));
    }
}

fn cleanup_transcription_temp_files(audio_path: &Path, output_base: &Path) {
    let _ = std::fs::remove_file(audio_path);
    cleanup_transcription_output_files(output_base);
}

fn get_executable_dir() -> Result<PathBuf, String> {
    let mut exe_dir = std::env::current_exe()
        .map_err(|e| format!("Failed to get exe path: {}", e))?;
    exe_dir.pop();
    Ok(exe_dir)
}

fn get_whisper_tools_dir() -> Result<PathBuf, String> {
    let exe_dir = get_executable_dir()?;
    let tools_dir = exe_dir.join("tools");
    std::fs::create_dir_all(&tools_dir)
        .map_err(|e| format!("Failed to create tools directory: {}", e))?;
    Ok(tools_dir)
}

fn get_whisper_search_paths() -> Result<Vec<PathBuf>, String> {
    let exe_dir = get_executable_dir()?;
    let tools_dir = get_whisper_tools_dir()?;

    Ok(vec![
        tools_dir.join("whisper-cli.exe"),
        exe_dir.join("whisper-cli.exe"),
        tools_dir.join("whisper.exe"),
        exe_dir.join("whisper.exe"),
    ])
}

fn find_whisper_path() -> Result<Option<PathBuf>, String> {
    for path in get_whisper_search_paths()? {
        if path.exists() {
            return Ok(Some(path));
        }
    }

    Ok(None)
}

fn find_file_recursively(root: &Path, file_name: &str) -> Result<Option<PathBuf>, String> {
    if !root.exists() {
        return Ok(None);
    }

    let entries = std::fs::read_dir(root)
        .map_err(|e| format!("Failed to read {:?}: {}", root, e))?;

    for entry in entries {
        let entry = entry.map_err(|e| format!("Failed to read entry: {}", e))?;
        let path = entry.path();

        if path.is_dir() {
            if let Some(found) = find_file_recursively(&path, file_name)? {
                return Ok(Some(found));
            }
        } else if path
            .file_name()
            .and_then(|name| name.to_str())
            .map(|name| name.eq_ignore_ascii_case(file_name))
            .unwrap_or(false)
        {
            return Ok(Some(path));
        }
    }

    Ok(None)
}

async fn install_whisper_binary() -> Result<PathBuf, String> {
    if let Some(existing_path) = find_whisper_path()? {
        return Ok(existing_path);
    }

    let tools_dir = get_whisper_tools_dir()?;
    let whisper_path = tools_dir.join("whisper-cli.exe");

    // Уже существует?
    if whisper_path.exists() {
        return Ok(whisper_path);
    }

    // Создаём временную директорию для распаковки
    let temp_dir = std::env::temp_dir();
    let zip_path = temp_dir.join("whisper.zip");
    let extract_dir = temp_dir.join("whisper-extract");

    let _ = std::fs::remove_file(&zip_path);
    let _ = std::fs::remove_dir_all(&extract_dir);

    // Стабильная ссылка на актуальный x64 Windows-бандл последнего релиза.
    // GitHub сам редиректит на текущий tag, поэтому не зависим от устаревшего hardcode по версии.
    let url = "https://github.com/ggml-org/whisper.cpp/releases/latest/download/whisper-bin-x64.zip";

    println!("📥 Downloading whisper runtime from {}", url);
    println!("📁 Target location: {:?}", whisper_path);

    let response = reqwest::get(url)
        .await
        .map_err(|e| format!("Failed to fetch whisper: {}", e))?;

    if !response.status().is_success() {
        return Err(format!("Failed to download whisper: HTTP {}", response.status()));
    }

    let zip_data = response.bytes().await
        .map_err(|e| format!("Failed to read zip: {}", e))?;

    std::fs::write(&zip_path, zip_data)
        .map_err(|e| format!("Failed to write zip: {}", e))?;

    println!("📦 Extracting whisper runtime...");

    let mut unzip_command = Command::new("powershell");
    configure_hidden_command(&mut unzip_command);
    let output = unzip_command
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
        println!("❌ PowerShell error: {}", stderr);
        return Err(format!("Failed to extract zip: {}", stderr));
    }

    let source_exe = find_file_recursively(&extract_dir, "whisper-cli.exe")?
        .or_else(|| find_file_recursively(&extract_dir, "whisper.exe").ok().flatten())
        .ok_or("whisper-cli.exe not found inside archive")?;
    let source_dir = source_exe
        .parent()
        .ok_or("Failed to determine extracted whisper directory")?;

    println!("📋 Copying whisper runtime from {:?} to {:?}", source_dir, tools_dir);

    let entries = std::fs::read_dir(source_dir)
        .map_err(|e| format!("Failed to read extracted whisper directory: {}", e))?;

    for entry in entries {
        let entry = entry.map_err(|e| format!("Failed to read extracted file entry: {}", e))?;
        let source_path = entry.path();
        if !source_path.is_file() {
            continue;
        }

        let file_name = source_path
            .file_name()
            .ok_or("Failed to get extracted file name")?;
        let target_path = tools_dir.join(file_name);
        std::fs::copy(&source_path, &target_path)
            .map_err(|e| format!("Failed to copy {:?}: {}", file_name, e))?;
    }

    let _ = std::fs::remove_dir_all(extract_dir);

    if whisper_path.exists() {
        println!("✅ whisper runtime installed successfully at: {:?}", whisper_path);
        Ok(whisper_path)
    } else {
        Err("whisper-cli.exe not found after installation".to_string())
    }
}

async fn ensure_whisper_available() -> Result<PathBuf, String> {
    if let Some(existing_path) = find_whisper_path()? {
        return Ok(existing_path);
    }

    match install_whisper_binary().await {
        Ok(path) => Ok(path),
        Err(download_error) => {
            let install_dir = get_whisper_tools_dir()?;
            Err(format!(
                "whisper CLI runtime not found and automatic installation failed: {}.\n\
                 Download it from:\n\
                 https://github.com/ggerganov/whisper.cpp/releases\n\
                 Place the Windows x64 runtime files in: {:?}",
                download_error,
                install_dir
            ))
        }
    }
}

/// Список скачанных моделей
#[tauri::command]
fn get_downloaded_models() -> Result<Vec<String>, String> {
    let models_dir = get_models_dir()?;
    let mut models = Vec::new();

    let entries = std::fs::read_dir(&models_dir)
        .map_err(|e| format!("Failed to read models directory: {}", e))?;

    for entry in entries {
        let entry = entry.map_err(|e| format!("Failed to read entry: {}", e))?;
        let path = entry.path();

        if path.is_file() {
            if let Some(name) = path.file_name().and_then(|n| n.to_str()) {
                // Преобразуем "ggml-tiny.bin" -> "tiny"
                if let Some(stripped) = name.strip_prefix("ggml-") {
                    if let Some(model_name) = stripped.strip_suffix(".bin") {
                        models.push(model_name.to_string());
                    }
                }
            }
        }
    }

    Ok(models)
}

/// Удалить модель
#[tauri::command]
fn delete_model(model_name: &str) -> Result<(), String> {
    let model_path = get_model_path(model_name)?;

    if model_path.exists() {
        std::fs::remove_file(&model_path)
            .map_err(|e| format!("Failed to delete model: {}", e))?;
    }

    Ok(())
}

/// Скачать модель по URL и сохранить в файловую систему
#[tauri::command]
async fn download_model(model_name: &str, url: &str, expected_size: Option<u64>, app: AppHandle) -> Result<(), String> {
    let model_path = get_model_path(model_name)?;
    let temp_path = PathBuf::from(format!("{}.part", model_path.display()));
    let _ = std::fs::remove_file(&temp_path);

    println!("📥 Downloading model {} from {}", model_name, url);

    // Скачиваем файл
    let response = reqwest::get(url)
        .await
        .map_err(|e| format!("Failed to fetch model: {}", e))?;

    if !response.status().is_success() {
        return Err(format!("Failed to download model: HTTP {}", response.status()));
    }

    let total_bytes = response.content_length().unwrap_or(0);
    let mut bytes_received = 0;

    {
        let mut file = std::io::BufWriter::new(
            std::fs::File::create(&temp_path)
                .map_err(|e| format!("Failed to create temp model file: {}", e))?
        );

        let mut stream = response.bytes_stream();

        use futures_util::StreamExt;
        while let Some(chunk) = stream.next().await {
            let chunk = match chunk {
                Ok(chunk) => chunk,
                Err(e) => {
                    let _ = std::fs::remove_file(&temp_path);
                    return Err(format!("Failed to read chunk: {}", e));
                }
            };

            if let Err(e) = file.write_all(&chunk) {
                let _ = std::fs::remove_file(&temp_path);
                return Err(format!("Failed to write chunk: {}", e));
            }

            bytes_received += chunk.len();
            if total_bytes > 0 {
                let progress = (bytes_received as f64 / total_bytes as f64) * 100.0;
                println!("📥 Download progress: {:.1}%", progress);

                // Отправляем прогресс во фронтенд
                let _ = app.emit("model-download-progress", progress);
            }
        }

        if let Err(e) = file.flush() {
            let _ = std::fs::remove_file(&temp_path);
            return Err(format!("Failed to flush file: {}", e));
        }
    }

    let actual_size = std::fs::metadata(&temp_path)
        .map_err(|e| format!("Failed to verify downloaded model: {}", e))?
        .len();

    let expected_size = expected_size.or(if total_bytes > 0 { Some(total_bytes) } else { None });

    if let Some(expected_size) = expected_size {
        if actual_size != expected_size {
            let _ = std::fs::remove_file(&temp_path);
            return Err(format!(
                "Downloaded model is incomplete or corrupted (expected {} bytes, got {}). The broken file was removed. Download it again.",
                expected_size,
                actual_size
            ));
        }
    }

    if actual_size == 0 {
        let _ = std::fs::remove_file(&temp_path);
        return Err("Downloaded model is empty. The broken file was removed. Download it again.".to_string());
    }

    if model_path.exists() {
        std::fs::remove_file(&model_path)
            .map_err(|e| format!("Failed to remove old model: {}", e))?;
    }

    if let Err(e) = std::fs::rename(&temp_path, &model_path) {
        let _ = std::fs::remove_file(&temp_path);
        return Err(format!("Failed to finalize model file: {}", e));
    }

    println!("✅ Model downloaded successfully: {:?}", model_path);

    Ok(())
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "camelCase")]
struct OnlineTranscriptionRequest {
    endpoint: String,
    api_key: String,
    model: String,
    file_name: String,
    language: Option<String>,
    audio_bytes: Vec<u8>,
}

#[derive(serde::Serialize)]
#[serde(rename_all = "camelCase")]
struct OnlineTranscriptionResponse {
    text: String,
    remaining_requests: Option<String>,
    limit_requests: Option<String>,
    reset_requests: Option<String>,
    remaining_tokens: Option<String>,
}

#[tauri::command]
async fn transcribe_online_audio(request: OnlineTranscriptionRequest) -> Result<OnlineTranscriptionResponse, String> {
    let file_part = reqwest::multipart::Part::bytes(request.audio_bytes)
        .file_name(request.file_name.clone())
        .mime_str("audio/wav")
        .map_err(|error| format!("Failed to prepare audio payload: {}", error))?;

    let mut form = reqwest::multipart::Form::new()
        .part("file", file_part)
        .text("model", request.model.clone());

    if let Some(language) = request.language.as_ref().map(|value| value.trim()).filter(|value| !value.is_empty()) {
        form = form.text("language", language.to_string());
    }

    let client = reqwest::Client::new();
    let response = client
        .post(&request.endpoint)
        .bearer_auth(&request.api_key)
        .multipart(form)
        .send()
        .await
        .map_err(|error| format!("Failed to send transcription request: {}", error))?;

    let headers = response.headers().clone();
    let status = response.status();
    let body = response
        .text()
        .await
        .map_err(|error| format!("Failed to read transcription response: {}", error))?;

    if !status.is_success() {
        let message = serde_json::from_str::<serde_json::Value>(&body)
            .ok()
            .and_then(|value| {
                value
                    .get("error")
                    .and_then(|error| {
                        if let Some(message) = error.as_str() {
                            Some(message.to_string())
                        } else {
                            error
                                .get("message")
                                .and_then(|message| message.as_str())
                                .map(|message| message.to_string())
                        }
                    })
                    .or_else(|| value.get("message").and_then(|message| message.as_str()).map(|message| message.to_string()))
            })
            .unwrap_or_else(|| body.clone());

        return Err(format!("HTTP {}: {}", status, message));
    }

    let payload = serde_json::from_str::<serde_json::Value>(&body)
        .map_err(|error| format!("Failed to parse transcription response: {}", error))?;

    let text = payload
        .get("text")
        .and_then(|value| value.as_str())
        .unwrap_or_default()
        .to_string();

    let read_header = |name: &str| {
        headers
            .get(name)
            .and_then(|value| value.to_str().ok())
            .map(|value| value.trim().to_string())
            .filter(|value| !value.is_empty())
    };

    let remaining_requests = read_header("x-ratelimit-remaining-requests")
        .or_else(|| read_header("ratelimit-remaining-requests"));
    let limit_requests = read_header("x-ratelimit-limit-requests")
        .or_else(|| read_header("ratelimit-limit-requests"));
    let reset_requests = read_header("x-ratelimit-reset-requests")
        .or_else(|| read_header("ratelimit-reset-requests"));
    let remaining_tokens = read_header("x-ratelimit-remaining-tokens")
        .or_else(|| read_header("ratelimit-remaining-tokens"));

    Ok(OnlineTranscriptionResponse {
        text,
        remaining_requests,
        limit_requests,
        reset_requests,
        remaining_tokens,
    })
}

/// Получить размер модели в байтах
#[tauri::command]
fn get_model_size(model_name: &str) -> Result<u64, String> {
    let model_path = get_model_path(model_name)?;

    if !model_path.exists() {
        return Ok(0);
    }

    let metadata = std::fs::metadata(&model_path)
        .map_err(|e| format!("Failed to get model metadata: {}", e))?;

    Ok(metadata.len())
}

/// Информация о репозитории для передачи на фронтенд
#[derive(serde::Serialize)]
struct RepositoryInfo {
    id: String,
    name: String,
    description: String,
}

/// Информация о модели для передачи на фронтенд
#[derive(serde::Serialize)]
struct ModelInfo {
    name: String,
    id: String,
    size_bytes: u64,
    size_formatted: String,
    download_url: String,
    repo_id: String,
}

/// Получить список доступных репозиториев с моделями
#[tauri::command]
fn get_available_repositories() -> Vec<RepositoryInfo> {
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

/// Получить список доступных моделей whisper.cpp с HuggingFace
#[tauri::command]
async fn get_available_models(repo_id: Option<String>) -> Result<Vec<ModelInfo>, String> {
    let repo_id = repo_id.unwrap_or_else(|| "ggerganov/whisper.cpp".to_string());
    // Используем /tree/main endpoint чтобы получить размеры файлов
    let api_url = format!("https://huggingface.co/api/models/{}/tree/main", repo_id);

    println!("🔍 Fetching models list from HuggingFace API: {}", api_url);

    let response = reqwest::get(&api_url)
        .await
        .map_err(|e| format!("Failed to fetch models list: {}", e))?;

    if !response.status().is_success() {
        return Err(format!("HuggingFace API returned HTTP {}", response.status()));
    }

    // Tree API возвращает массив файлов с полями type, path, size
    #[derive(serde::Deserialize)]
    struct TreeFile {
        #[serde(rename = "type")]
        file_type: String,
        path: String,
        size: Option<u64>,
    }

    let files: Vec<TreeFile> = response
        .json::<Vec<TreeFile>>()
        .await
        .map_err(|e| format!("Failed to parse API response: {}", e))?;

    // Фильтруем только .bin файлы моделей ggml
    let model_files: Vec<ModelInfo> = files
        .into_iter()
        .filter(|file| {
            file.file_type == "file"
                && file.path.starts_with("ggml-")
                && file.path.ends_with(".bin")
                // Пропускаем английские-only модели
                && !file.path.contains(".en.")
        })
        .map(|file| {
            let filename: &str = &file.path;
            // Извлекаем имя модели из "ggml-tiny.bin" -> "tiny"
            let model_id = filename
                .strip_prefix("ggml-")
                .and_then(|s: &str| s.strip_suffix(".bin"))
                .unwrap_or(filename)
                .to_string();

            let size = file.size.unwrap_or(0);
            let size_formatted = if size >= 1_000_000_000 {
                format!("{:.1} GB", size as f64 / 1_000_000_000.0)
            } else if size >= 1_000_000 {
                format!("{:.0} MB", size as f64 / 1_000_000.0)
            } else {
                format!("{:.0} KB", size as f64 / 1_000.0)
            };

            let download_url = format!(
                "https://huggingface.co/{}/resolve/main/{}",
                repo_id, filename
            );

            ModelInfo {
                name: format_model_name(&model_id),
                id: model_id,
                size_bytes: size,
                size_formatted,
                download_url,
                repo_id: repo_id.to_string(),
            }
        })
        .collect();

    println!("✅ Found {} models from {}", model_files.len(), repo_id);

    Ok(model_files)
}

/// Форматирует имя модели для отображения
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
            // Capitalize first letter
            let mut chars = id.chars();
            match chars.next() {
                None => String::new(),
                Some(first) => first.to_uppercase().collect::<String>() + chars.as_str(),
            }
        }
    }
}

/// Результат транскрибации с ID
#[derive(serde::Serialize)]
struct TranscriptionResult {
    text: String,
    id: String,
}

/// Транскрибация аудио через Whisper CLI (оффлайн)
#[tauri::command]
async fn transcribe_offline(
    audio_data: Vec<u8>,
    model_name: &str,
    app: AppHandle,
    fast_mode: Option<bool>,
    recognition_language: Option<String>,
) -> Result<TranscriptionResult, String> {
    println!("🎤 Starting offline transcription with model: {}", model_name);
    println!("📁 Audio data size: {} bytes", audio_data.len());

    // Отправляем событие старта транскрипции
    let _ = app.emit("transcription-progress", 0.0);

    // Получаем путь к модели
    let model_path = get_model_path(model_name)?;
    if !model_path.exists() {
        return Err(format!("Model file not found: {:?}", model_path));
    }

    println!("📂 Using model: {:?}", model_path);

    // Используем AppData/Local/voca/temp вместо system temp чтобы избежать 8.3 имён
    let temp_base = dirs::data_local_dir()
        .ok_or("Failed to get data dir")?;
    let voca_temp = temp_base.join("voca").join("temp");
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
                .map_err(|e| format!("Failed to create temp audio file: {}", e))?
        );
        file.write_all(&audio_data)
            .map_err(|e| format!("Failed to write audio data: {}", e))?;
        file.flush()
            .map_err(|e| format!("Failed to flush audio file: {}", e))?;
    }

    println!("🎵 Wrote audio to: {:?}", audio_path);

    let exe_path = match ensure_whisper_available().await {
        Ok(path) => path,
        Err(error) => {
            cleanup_transcription_temp_files(&audio_path, &output_base);
            return Err(error);
        }
    };

    println!("🔧 Using whisper CLI: {:?}", exe_path);

    // Убираем хвосты от предыдущих запусков
    cleanup_transcription_output_files(&output_base);

    // Параметры для быстрого режима vs точного режима
    let fast_mode = fast_mode.unwrap_or(false);
    let threads = if fast_mode {
        12  // Быстро
    } else {
        8   // Точно
    };
    let whisper_language = recognition_language
        .as_deref()
        .map(str::trim)
        .filter(|lang| !lang.is_empty())
        .unwrap_or("auto");

    println!(
        "🚀 Mode: {} (threads: {}, language: {})",
        if fast_mode { "FAST" } else { "ACCURATE" },
        threads,
        whisper_language
    );

    // Используем -otxt для простого текстового вывода
    // -np = no-prints (не выводить в консоль)
    // -nt = no-timestamps (не выводить временные метки в файл)
    let mut cmd = Command::new(&exe_path);
    configure_hidden_command(&mut cmd);
    cmd.arg("-m")
       .arg(&model_path)
       .arg("-f")
       .arg(&audio_path)
       .arg("-otxt")
       .arg("-of")
       .arg(&output_base)
       .arg("-l").arg(whisper_language)
       .arg("-t").arg(threads.to_string())
       .arg("-nt")
       .arg("-np");

    let output = match cmd.output() {
        Ok(output) => output,
        Err(error) => {
            cleanup_transcription_temp_files(&audio_path, &output_base);
            return Err(format!("Failed to execute whisper: {}", error));
        }
    };

    println!("📊 Whisper stdout: {}", String::from_utf8_lossy(&output.stdout));
    println!("📊 Whisper stderr: {}", String::from_utf8_lossy(&output.stderr));
    println!("📊 Exit code: {:?}", output.status.code());
    println!("📂 Output file exists: {:?}", output_path.exists());

    if !output.status.success() {
        let stderr = String::from_utf8_lossy(&output.stderr);
        let stdout = String::from_utf8_lossy(&output.stdout);
        let model_size = std::fs::metadata(&model_path).map(|meta| meta.len()).unwrap_or(0);
        cleanup_transcription_temp_files(&audio_path, &output_base);

        if stderr.contains("failed to initialize whisper context") {
            return Err(format!(
                "Whisper could not load the '{}' model. The model file may be incomplete or corrupted (current size: {} bytes). Delete this model in Settings and download it again.\n\nstderr:\n{}",
                model_name,
                model_size,
                stderr
            ));
        }

        return Err(format!("Whisper failed:\n{}\n{}", stdout, stderr));
    }

    // Читаем результат
    if !output_path.exists() {
        let stdout = String::from_utf8_lossy(&output.stdout);
        let stderr = String::from_utf8_lossy(&output.stderr);
        cleanup_transcription_temp_files(&audio_path, &output_base);
        return Err(format!(
            "Whisper finished without creating transcript file.\nstdout:\n{}\nstderr:\n{}",
            stdout,
            stderr
        ));
    }

    let text = match std::fs::read_to_string(&output_path) {
        Ok(text) => text,
        Err(error) => {
            cleanup_transcription_temp_files(&audio_path, &output_base);
            return Err(format!("Failed to read output file: {}", error));
        }
    };

    // Перемещаем аудио файл в папку transcripts
    let transcripts_dir = get_transcripts_dir()?;
    // Создаём папку с читаемым именем даты
    let folder_name = format_timestamp_for_folder(timestamp);
    let transcript_dir = transcripts_dir.join(&folder_name);
    std::fs::create_dir_all(&transcript_dir)
        .map_err(|e| format!("Failed to create transcript directory: {}", e))?;

    let final_audio_path = transcript_dir.join("audio.wav");
    std::fs::copy(&audio_path, &final_audio_path)
        .map_err(|e| format!("Failed to copy audio file: {}", e))?;
    println!("💾 Saved audio to: {:?}", final_audio_path);

    // Убираем временные файлы из temp папки
    cleanup_transcription_output_files(&output_base);
    let _ = std::fs::remove_file(&audio_path);

    // Пост-обработка текста: убираем лишние пробелы и переносы, объединяем в одну строку
    let result: String = text
        .lines()
        .map(|line| line.trim())
        .filter(|line| !line.is_empty())
        .collect::<Vec<&str>>()
        .join(" ");

    println!("✅ Transcription complete: {} characters", result.len());
    println!("📁 Transcript folder: {}", folder_name);

    let _ = app.emit("transcription-progress", 100.0);
    Ok(TranscriptionResult {
        text: result,
        id: folder_name,
    })
}

/// Проверить наличие whisper.exe
#[tauri::command]
fn check_whisper() -> Result<bool, String> {
    Ok(find_whisper_path()?.is_some())
}

/// Скачать whisper.exe для Windows (автоматически при первом запуске)
#[tauri::command]
async fn download_whisper() -> Result<String, String> {
    let installed_path = install_whisper_binary().await?;
    Ok(format!("whisper runtime installed at: {:?}", installed_path))
}

// ---------------------------------------------------------------------------
// SQLite Database Commands
// ---------------------------------------------------------------------------

/// Инициализировать базу данных
#[tauri::command]
fn db_init() -> Result<(), String> {
    database::init_database()
}

/// Сохранить транскрипцию в базу данных
#[tauri::command]
fn db_save_transcript(
    id: String,
    transcript: String,
    word_count: u32,
    character_count: u32,
    duration_seconds: f64,
    transcription_mode: String,
    recognition_language: Option<String>,
    target_app: Option<String>,
    created_at: String,
) -> Result<(), String> {
    database::save_transcript(
        id,
        transcript,
        word_count,
        character_count,
        duration_seconds,
        transcription_mode,
        recognition_language,
        target_app,
        created_at,
    )
}

/// Получить все транскрипции из локальной базы
#[tauri::command]
fn db_get_transcripts(limit: Option<usize>, offset: Option<usize>) -> Result<Vec<database::TranscriptRecord>, String> {
    database::get_transcripts(limit, offset)
}

/// Получить транскрипцию по ID
#[tauri::command]
fn db_get_transcript(id: String) -> Result<Option<database::TranscriptRecord>, String> {
    database::get_transcript(&id)
}

/// Удалить транскрипцию из локальной базы
#[tauri::command]
fn db_delete_transcript(id: String) -> Result<bool, String> {
    database::delete_transcript(&id)
}

/// Получить несинхронизированные транскрипции
#[tauri::command]
fn db_get_pending_sync() -> Result<Vec<database::TranscriptRecord>, String> {
    database::get_pending_sync()
}

/// Отметить транскрипцию как синхронизированную
#[tauri::command]
fn db_mark_as_synced(id: String) -> Result<(), String> {
    database::mark_as_synced(&id)
}

/// Получить статистику из локальной базы
#[tauri::command]
fn db_get_stats() -> Result<database::StatsRecord, String> {
    database::get_stats()
}

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let hotkey_runtime = Arc::new(HotkeyRuntime::default());
    let audio_ducking_runtime = AudioDuckingRuntime::default();

    tauri::Builder::default()
        .manage(hotkey_runtime)
        .manage(audio_ducking_runtime)
        .plugin(tauri_plugin_opener::init())
        .plugin(tauri_plugin_autostart::Builder::new().build())
        .plugin(tauri_plugin_deep_link::init())
        .plugin(tauri_plugin_single_instance::init(|app, _args, _cwd| {
            if let Some(window) = app.get_webview_window("main") {
                let _ = window.show();
                let _ = window.unminimize();
                let _ = window.set_focus();
            }
        }))
        .setup(move |app| {
            if let Some(main_window) = app.get_webview_window("main") {
                let app_handle = app.handle().clone();
                main_window.on_window_event(move |event| {
                    if matches!(event, WindowEvent::CloseRequested { .. }) {
                        app_handle.exit(0);
                    }
                });
            }

            // Инициализируем локальную базу данных
            if let Err(e) = database::init_database() {
                eprintln!("Failed to initialize database: {}", e);
            }

            recover_audio_ducking_state_on_startup();

            // Инициализация глобального хука на настраиваемую горячую клавишу
            let app_handle = app.handle().clone();
            let hotkey_runtime = app.state::<Arc<HotkeyRuntime>>().inner().clone();
            let recording_active = Arc::new(AtomicBool::new(false));

            let recording_active_clone = recording_active.clone();
            let hotkey_runtime_clone = hotkey_runtime.clone();

            thread::spawn(move || {
                if let Err(error) = listen(move |event| {
                    if hotkey_runtime_clone.capture_active.load(Ordering::SeqCst) {
                        return;
                    }

                    let event_name = event.name.clone();
                    let configured_keys = match hotkey_runtime_clone.config.lock() {
                        Ok(config) => config.keys.clone(),
                        Err(lock_error) => {
                            eprintln!("Failed to read hotkey config: {}", lock_error);
                            return;
                        }
                    };

                    if configured_keys.is_empty() {
                        return;
                    }

                    match event.event_type {
                        EventType::KeyPress(key) => {
                            if let Some(key_name) = normalize_rdev_key(key, event_name.as_deref()) {
                                let should_start = match hotkey_runtime_clone.pressed_keys.lock() {
                                    Ok(mut pressed_keys) => {
                                        pressed_keys.insert(key_name);
                                        !recording_active_clone.load(Ordering::SeqCst)
                                            && configured_keys
                                                .iter()
                                                .all(|configured_key| pressed_keys.contains(configured_key))
                                    }
                                    Err(lock_error) => {
                                        eprintln!("Failed to track pressed keys: {}", lock_error);
                                        false
                                    }
                                };

                                if should_start {
                                    println!("Recording hotkey pressed - starting recording");
                                    recording_active_clone.store(true, Ordering::SeqCst);
                                    let _ = app_handle.emit("recording-start", ());
                                }
                            }
                        }
                        EventType::KeyRelease(key) => {
                            if let Some(key_name) = normalize_rdev_key(key, event_name.as_deref()) {
                                if let Ok(mut pressed_keys) = hotkey_runtime_clone.pressed_keys.lock() {
                                    pressed_keys.remove(&key_name);
                                }

                                if recording_active_clone.load(Ordering::SeqCst)
                                    && configured_keys.iter().any(|configured_key| configured_key == &key_name)
                                {
                                    println!("Recording hotkey released - stopping recording");
                                    recording_active_clone.store(false, Ordering::SeqCst);

                                    if let Ok(mut pressed_keys) = hotkey_runtime_clone.pressed_keys.lock() {
                                        pressed_keys.clear();
                                    }

                                    let _ = app_handle.emit("recording-stop", ());
                                }
                            }
                        }
                        _ => {}
                    }
                }) {
                    eprintln!("Error: {:?}", error);
                }
            });

            println!("Global hotkey hook initialized!");
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            greet,
            set_recording_hotkey,
            set_hotkey_capture_state,
            play_recording_feedback,
            begin_audio_ducking,
            end_audio_ducking,
            paste_text_to_active_window,
            get_active_window_info,
            open_recording_window,
            close_recording_window,
            toggle_recording_window,
            get_downloaded_models,
            delete_model,
            get_model_size,
            download_model,
            transcribe_online_audio,
            get_available_repositories,
            get_available_models,
            transcribe_offline,
            check_whisper,
            download_whisper,
            save_transcript_with_audio,
            delete_transcript,
            open_transcripts_folder,
            open_transcript_folder,
            check_transcript_folder_exists,
            get_existing_transcript_ids,
            // Database commands
            db_init,
            db_save_transcript,
            db_get_transcripts,
            db_get_transcript,
            db_delete_transcript,
            db_get_pending_sync,
            db_mark_as_synced,
            db_get_stats
        ])
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
