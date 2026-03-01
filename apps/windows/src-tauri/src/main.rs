// Prevent additional console windows when Windows launches a second instance for deep links.
#![cfg_attr(target_os = "windows", windows_subsystem = "windows")]

fn main() {
    tauri_app_lib::run()
}
