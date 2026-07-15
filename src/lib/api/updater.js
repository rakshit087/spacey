import { isTauri } from "@tauri-apps/api/core";
import { relaunch } from "@tauri-apps/plugin-process";
import { check } from "@tauri-apps/plugin-updater";

export async function checkForUpdate() {
  if (!isTauri()) return null;
  return check();
}

export async function downloadAndInstallUpdate(update, onProgress) {
  await update.downloadAndInstall(onProgress);
}

export const relaunchApp = () => relaunch();
