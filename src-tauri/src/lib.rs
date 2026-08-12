pub mod cleaner;
mod commands;
pub mod persist;
mod scan_config;

use tauri::Manager;

#[cfg_attr(mobile, tauri::mobile_entry_point)]
pub fn run() {
    tauri::Builder::default()
        .plugin(tauri_plugin_updater::Builder::new().build())
        .plugin(tauri_plugin_process::init())
        .manage(commands::CleanerState::default())
        .setup(|app| {
            let state_path = app.path().app_data_dir()?.join("state.json");
            app.manage(commands::PersistStore::load(state_path));
            Ok(())
        })
        .invoke_handler(tauri::generate_handler![
            commands::get_state,
            commands::preview_clean,
            commands::cancel_clean,
            commands::confirm_clean
        ])
        .run(tauri::generate_context!())
        .expect("error while running Spacey");
}
