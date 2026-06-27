mod audio;
mod database;
mod hotkey;
mod paste;
mod paths;
mod storage;
mod transcription;
mod whisper;
mod window;

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Arc;
use std::thread;

use rdev::{EventType, listen};
use tauri::{Emitter, Manager, WindowEvent};

use audio::{AudioDuckingRuntime, recover_audio_ducking_on_startup};
use hotkey::{HotkeyRuntime, normalize_rdev_key};

// ── Database pass-through commands ─────────────────────────────────────────

#[tauri::command]
fn db_init() -> Result<(), String> {
    database::init_database()
}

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

#[tauri::command]
fn db_get_transcripts(
    limit: Option<usize>,
    offset: Option<usize>,
) -> Result<Vec<database::TranscriptRecord>, String> {
    database::get_transcripts(limit, offset)
}

#[tauri::command]
fn db_get_transcript(id: String) -> Result<Option<database::TranscriptRecord>, String> {
    database::get_transcript(&id)
}

#[tauri::command]
fn db_delete_transcript(id: String) -> Result<bool, String> {
    database::delete_transcript(&id)
}

#[tauri::command]
fn db_get_pending_sync() -> Result<Vec<database::TranscriptRecord>, String> {
    database::get_pending_sync()
}

#[tauri::command]
fn db_mark_as_synced(id: String) -> Result<(), String> {
    database::mark_as_synced(&id)
}

#[tauri::command]
fn db_get_stats() -> Result<database::StatsRecord, String> {
    database::get_stats()
}

// ── App entry point ────────────────────────────────────────────────────────

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    let hotkey_runtime = Arc::new(HotkeyRuntime::default());

    tauri::Builder::default()
        .manage(hotkey_runtime)
        .manage(AudioDuckingRuntime::default())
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

            if let Err(e) = database::init_database() {
                eprintln!("Failed to initialize database: {}", e);
            }

            recover_audio_ducking_on_startup();

            let app_handle = app.handle().clone();
            let hotkey_rt = app.state::<Arc<HotkeyRuntime>>().inner().clone();
            let recording_active = Arc::new(AtomicBool::new(false));
            let recording_active_clone = recording_active.clone();
            let hotkey_rt_clone = hotkey_rt.clone();

            thread::spawn(move || {
                if let Err(e) = listen(move |event| {
                    if hotkey_rt_clone.capture_active.load(Ordering::SeqCst) {
                        return;
                    }

                    let event_name = event.name.clone();
                    let configured_keys = match hotkey_rt_clone.config.lock() {
                        Ok(cfg) => cfg.keys.clone(),
                        Err(e) => {
                            eprintln!("Failed to read hotkey config: {}", e);
                            return;
                        }
                    };

                    if configured_keys.is_empty() {
                        return;
                    }

                    match event.event_type {
                        EventType::KeyPress(key) => {
                            let Some(key_name) = normalize_rdev_key(key, event_name.as_deref()) else {
                                return;
                            };
                            let should_start = match hotkey_rt_clone.pressed_keys.lock() {
                                Ok(mut keys) => {
                                    keys.insert(key_name);
                                    !recording_active_clone.load(Ordering::SeqCst)
                                        && configured_keys.iter().all(|k| keys.contains(k))
                                }
                                Err(e) => {
                                    eprintln!("Failed to track pressed keys: {}", e);
                                    false
                                }
                            };
                            if should_start {
                                recording_active_clone.store(true, Ordering::SeqCst);
                                let _ = app_handle.emit("recording-start", ());
                            }
                        }
                        EventType::KeyRelease(key) => {
                            let Some(key_name) = normalize_rdev_key(key, event_name.as_deref()) else {
                                return;
                            };
                            if let Ok(mut keys) = hotkey_rt_clone.pressed_keys.lock() {
                                keys.remove(&key_name);
                            }
                            if recording_active_clone.load(Ordering::SeqCst)
                                && configured_keys.iter().any(|k| k == &key_name)
                            {
                                recording_active_clone.store(false, Ordering::SeqCst);
                                if let Ok(mut keys) = hotkey_rt_clone.pressed_keys.lock() {
                                    keys.clear();
                                }
                                let _ = app_handle.emit("recording-stop", ());
                            }
                        }
                        _ => {}
                    }
                }) {
                    eprintln!("Global hotkey listener error: {:?}", e);
                }
            });

            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            // Hotkey
            hotkey::set_recording_hotkey,
            hotkey::set_hotkey_capture_state,
            // Audio
            audio::play_recording_feedback,
            audio::begin_audio_ducking,
            audio::end_audio_ducking,
            // Paste
            paste::paste_text_to_active_window,
            // Window
            window::get_active_window_info,
            window::open_recording_window,
            window::close_recording_window,
            window::toggle_recording_window,
            // Online transcription
            transcription::transcribe_online_audio,
            // Whisper / offline
            whisper::get_downloaded_models,
            whisper::delete_model,
            whisper::get_model_size,
            whisper::download_model,
            whisper::get_available_repositories,
            whisper::get_available_models,
            whisper::transcribe_offline,
            whisper::check_whisper,
            whisper::download_whisper,
            // File storage
            storage::save_transcript_with_audio,
            storage::delete_transcript,
            storage::open_transcripts_folder,
            storage::open_transcript_folder,
            storage::check_transcript_folder_exists,
            storage::get_existing_transcript_ids,
            // SQLite
            db_init,
            db_save_transcript,
            db_get_transcripts,
            db_get_transcript,
            db_delete_transcript,
            db_get_pending_sync,
            db_mark_as_synced,
            db_get_stats,
        ])
        .run(tauri::generate_context!())
        .expect("error while running tauri application");
}
