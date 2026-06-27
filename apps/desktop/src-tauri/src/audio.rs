use std::sync::Mutex;
use std::thread;
use tauri::State;
use crate::paths::get_data_dir;

#[cfg(target_os = "macos")]
use std::process::Command;

#[cfg(target_os = "windows")]
use windows::{
    core::PCSTR,
    Win32::Foundation::RPC_E_CHANGED_MODE,
    Win32::Media::Audio::{
        PlaySoundA, IMMDeviceEnumerator, MMDeviceEnumerator,
        SND_MEMORY, SND_NODEFAULT, eMultimedia, eRender,
    },
    Win32::Media::Audio::Endpoints::{IAudioEndpointVolume, IAudioMeterInformation},
    Win32::System::Com::{
        CoCreateInstance, CoInitializeEx, CoUninitialize, CLSCTX_ALL, COINIT_APARTMENTTHREADED,
    },
};

// ── Constants ──────────────────────────────────────────────────────────────

const DUCK_FACTOR: f32 = 0.22;
const DUCK_SKIP_THRESHOLD: f32 = 0.06;

#[cfg(target_os = "windows")]
const DUCK_FLOOR: f32 = 0.03;

#[cfg(target_os = "windows")]
const AUDIO_ACTIVE_PEAK_THRESHOLD: f32 = 0.015;

// ── Types ──────────────────────────────────────────────────────────────────

#[derive(Default)]
pub struct AudioDuckingRuntime {
    pub state: Mutex<AudioDuckingSnapshot>,
}

#[derive(Clone, Default, serde::Serialize, serde::Deserialize)]
#[serde(rename_all = "camelCase")]
pub struct AudioDuckingSnapshot {
    pub active: bool,
    pub original_volume: Option<f32>,
}

#[derive(serde::Deserialize)]
#[serde(rename_all = "lowercase")]
pub enum RecordingFeedbackSound {
    Start,
    Stop,
}

// ── Persistence ────────────────────────────────────────────────────────────

fn ducking_state_path() -> Result<std::path::PathBuf, String> {
    Ok(get_data_dir()?.join("audio_ducking_state.json"))
}

fn persist_ducking_state(snapshot: &AudioDuckingSnapshot) -> Result<(), String> {
    let path = ducking_state_path()?;
    let payload = serde_json::to_string(snapshot)
        .map_err(|e| format!("Failed to serialize audio ducking state: {}", e))?;
    std::fs::write(path, payload)
        .map_err(|e| format!("Failed to persist audio ducking state: {}", e))
}

fn clear_ducking_state_file() {
    if let Ok(path) = ducking_state_path() {
        let _ = std::fs::remove_file(path);
    }
}

fn read_persisted_ducking_state() -> Option<AudioDuckingSnapshot> {
    let path = ducking_state_path().ok()?;
    let content = std::fs::read_to_string(path).ok()?;
    serde_json::from_str::<AudioDuckingSnapshot>(&content).ok()
}

// ── Win32 helpers ──────────────────────────────────────────────────────────

#[cfg(target_os = "windows")]
fn with_audio_endpoint_volume<T>(
    op: impl FnOnce(&IAudioEndpointVolume) -> Result<T, String>,
) -> Result<T, String> {
    let init = unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) };
    let should_uninit = init.is_ok();
    if !should_uninit && init != RPC_E_CHANGED_MODE {
        return Err(format!("COM init failed: {}", init));
    }
    let result = (|| {
        let enumerator: IMMDeviceEnumerator =
            unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL) }
                .map_err(|e| format!("Failed to create audio enumerator: {}", e))?;
        let device = unsafe { enumerator.GetDefaultAudioEndpoint(eRender, eMultimedia) }
            .map_err(|e| format!("Failed to get audio endpoint: {}", e))?;
        let endpoint: IAudioEndpointVolume = unsafe { device.Activate(CLSCTX_ALL, None) }
            .map_err(|e| format!("Failed to activate volume endpoint: {}", e))?;
        op(&endpoint)
    })();
    if should_uninit {
        unsafe { CoUninitialize() };
    }
    result
}

#[cfg(target_os = "windows")]
fn restore_volume(target: f32) -> Result<(), String> {
    with_audio_endpoint_volume(|ep| unsafe {
        ep.SetMasterVolumeLevelScalar(target, std::ptr::null())
            .map_err(|e| format!("Failed to restore volume: {}", e))
    })
}

#[cfg(target_os = "windows")]
fn is_audio_playing() -> Result<bool, String> {
    let init = unsafe { CoInitializeEx(None, COINIT_APARTMENTTHREADED) };
    let should_uninit = init.is_ok();
    if !should_uninit && init != RPC_E_CHANGED_MODE {
        return Err(format!("COM init failed: {}", init));
    }
    let result = (|| {
        let enumerator: IMMDeviceEnumerator =
            unsafe { CoCreateInstance(&MMDeviceEnumerator, None, CLSCTX_ALL) }
                .map_err(|e| format!("Failed to create audio enumerator: {}", e))?;
        let device = unsafe { enumerator.GetDefaultAudioEndpoint(eRender, eMultimedia) }
            .map_err(|e| format!("Failed to get audio endpoint: {}", e))?;
        let meter: IAudioMeterInformation = unsafe { device.Activate(CLSCTX_ALL, None) }
            .map_err(|e| format!("Failed to activate audio meter: {}", e))?;
        let peak = unsafe {
            meter.GetPeakValue()
                .map_err(|e| format!("Failed to read peak: {}", e))?
        };
        Ok(peak > AUDIO_ACTIVE_PEAK_THRESHOLD)
    })();
    if should_uninit {
        unsafe { CoUninitialize() };
    }
    result
}

// ── Startup recovery ───────────────────────────────────────────────────────

pub fn recover_audio_ducking_on_startup() {
    let Some(state) = read_persisted_ducking_state() else { return };
    if !state.active {
        clear_ducking_state_file();
        return;
    }
    #[cfg(target_os = "windows")]
    if let Some(vol) = state.original_volume {
        if let Err(e) = restore_volume(vol) {
            eprintln!("Failed to recover audio volume on startup: {}", e);
            return;
        }
    }
    clear_ducking_state_file();
}

// ── Sound feedback ─────────────────────────────────────────────────────────

fn build_wav(pattern: &[(f32, u32, f32, u32)]) -> Vec<u8> {
    const SAMPLE_RATE: u32 = 22_050;
    let total_samples: usize = pattern
        .iter()
        .map(|(_, dur, _, pause)| {
            ((*dur as u64) * SAMPLE_RATE as u64 / 1000) as usize
                + ((*pause as u64) * SAMPLE_RATE as u64 / 1000) as usize
        })
        .sum();

    let mut samples = Vec::with_capacity(total_samples);
    for (freq, dur, amp, pause) in pattern {
        let tone_n = ((*dur as u64) * SAMPLE_RATE as u64 / 1000) as usize;
        let attack = ((tone_n as f32) * 0.18).max(1.0) as usize;
        let release = ((tone_n as f32) * 0.28).max(1.0) as usize;
        for i in 0..tone_n {
            let t = i as f32 / SAMPLE_RATE as f32;
            let env_a = if i < attack { i as f32 / attack as f32 } else { 1.0 };
            let env_r = if i + release >= tone_n {
                (tone_n.saturating_sub(i)) as f32 / release as f32
            } else {
                1.0
            };
            let env = env_a.min(env_r).clamp(0.0, 1.0);
            let val = (2.0 * std::f32::consts::PI * freq * t).sin() * amp * env;
            samples.push((val * i16::MAX as f32) as i16);
        }
        let pause_n = ((*pause as u64) * SAMPLE_RATE as u64 / 1000) as usize;
        samples.extend(std::iter::repeat_n(0_i16, pause_n));
    }

    let data_size = (samples.len() * 2) as u32;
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
    for s in samples { wav.extend_from_slice(&s.to_le_bytes()); }
    wav
}

#[tauri::command]
pub fn play_recording_feedback(sound: RecordingFeedbackSound) -> Result<(), String> {
    thread::spawn(move || {
        let pattern: &[(f32, u32, f32, u32)] = match sound {
            RecordingFeedbackSound::Start => &[(440.0, 24, 0.058, 6), (590.0, 42, 0.046, 0)],
            RecordingFeedbackSound::Stop  => &[(360.0, 24, 0.038, 6), (285.0, 48, 0.030, 0)],
        };
        let wav = build_wav(pattern);

        #[cfg(target_os = "windows")]
        {
            let flags = SND_MEMORY | SND_NODEFAULT;
            let played = unsafe { PlaySoundA(PCSTR(wav.as_ptr()), None, flags) };
            if !played.as_bool() {
                eprintln!("play_recording_feedback: PlaySoundA failed");
            }
        }

        #[cfg(target_os = "macos")]
        {
            let tmp = std::env::temp_dir().join("voca_feedback.wav");
            if std::fs::write(&tmp, &wav).is_ok() {
                let _ = Command::new("afplay").arg(&tmp).output();
            }
        }
    });
    Ok(())
}

// ── Audio ducking ──────────────────────────────────────────────────────────

#[tauri::command]
pub fn begin_audio_ducking(runtime: State<'_, AudioDuckingRuntime>) -> Result<(), String> {
    {
        let state = runtime.state.lock()
            .map_err(|_| "Failed to lock audio ducking state")?;
        if state.active { return Ok(()); }
    }

    #[cfg(target_os = "windows")]
    {
        if !is_audio_playing()? { return Ok(()); }

        let mut state = runtime.state.lock()
            .map_err(|_| "Failed to lock audio ducking state")?;
        if state.active { return Ok(()); }

        let vol = with_audio_endpoint_volume(|ep| unsafe {
            ep.GetMasterVolumeLevelScalar()
                .map_err(|e| format!("Failed to read volume: {}", e))
        })?;

        if vol <= DUCK_SKIP_THRESHOLD { return Ok(()); }

        let ducked = (vol * DUCK_FACTOR).max(DUCK_FLOOR).min(vol);
        with_audio_endpoint_volume(|ep| unsafe {
            ep.SetMasterVolumeLevelScalar(ducked, std::ptr::null())
                .map_err(|e| format!("Failed to lower volume: {}", e))
        })?;

        state.active = true;
        state.original_volume = Some(vol);
        persist_ducking_state(&state.clone())?;
    }

    #[cfg(target_os = "macos")]
    {
        let out = Command::new("osascript")
            .arg("-e").arg("output volume of (get volume settings)")
            .output()
            .map_err(|e| format!("Failed to get system volume: {}", e))?;
        let vol_int: u32 = String::from_utf8_lossy(&out.stdout).trim().parse().unwrap_or(50);
        if vol_int as f32 / 100.0 <= DUCK_SKIP_THRESHOLD { return Ok(()); }

        let ducked = ((vol_int as f32 * DUCK_FACTOR) as u32).max(3).min(vol_int);
        let _ = Command::new("osascript")
            .arg("-e").arg(format!("set volume output volume {}", ducked))
            .output();

        let mut state = runtime.state.lock()
            .map_err(|_| "Failed to lock audio ducking state")?;
        state.active = true;
        state.original_volume = Some(vol_int as f32 / 100.0);
        persist_ducking_state(&state.clone())?;
    }

    Ok(())
}

#[tauri::command]
pub fn end_audio_ducking(runtime: State<'_, AudioDuckingRuntime>) -> Result<(), String> {
    let mut state = runtime.state.lock()
        .map_err(|_| "Failed to lock audio ducking state")?;

    let restore_vol = if state.active {
        state.original_volume
    } else {
        read_persisted_ducking_state().and_then(|s| s.original_volume)
    };

    let Some(vol) = restore_vol else {
        clear_ducking_state_file();
        return Ok(());
    };

    #[cfg(target_os = "windows")]
    restore_volume(vol)?;

    #[cfg(target_os = "macos")]
    {
        let vol_int = (vol * 100.0).round() as u32;
        let _ = Command::new("osascript")
            .arg("-e").arg(format!("set volume output volume {}", vol_int))
            .output();
    }

    state.active = false;
    state.original_volume = None;
    clear_ducking_state_file();
    Ok(())
}
