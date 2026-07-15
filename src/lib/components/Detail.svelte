<script>
  import ActivityPage from "./ActivityPage.svelte";
  import PlantScene from "./PlantScene.svelte";
  import ReviewChecklist from "./ReviewChecklist.svelte";
  import UpdateNotice from "./UpdateNotice.svelte";

  let {
    pane,
    preview,
    xp,
    totalCleans,
    history,
    lastReport,
    night,
    status,
    statusAccessory,
    busy,
    progress,
    excluded,
    update,
    phase,
    updateProgress,
    error,
    onScan,
    onTogglePath,
    onTogglePaths,
    onCancel,
    onConfirm,
    onInstallUpdate,
    onDismissUpdate,
  } = $props();

  let reviewing = $derived(Boolean(preview));
  let title = $derived(reviewing && pane === "home" ? "Review" : pane === "home" ? "Cleaner" : "Activity");
</script>

<main class="detail">
  <header class="toolbar" data-tauri-drag-region>
    <h1 class="toolbar-title" data-tauri-drag-region>{title}</h1>
    {#if pane === "home" && !reviewing}
      <button class="btn btn-default" disabled={busy} onclick={onScan}>Scan…</button>
    {/if}
  </header>

  {#if update}
    <UpdateNotice {update} {phase} progress={updateProgress} {error} onInstall={onInstallUpdate} onDismiss={onDismissUpdate} />
  {/if}

  <div class="content">
    <PlantScene {xp} {night} visible={pane === "home" && !reviewing} />
    {#if pane === "home" && preview}
      <ReviewChecklist
        report={preview}
        {excluded}
        {busy}
        {progress}
        {onTogglePath}
        {onTogglePaths}
        {onCancel}
        {onConfirm}
      />
    {/if}
    {#if pane === "stats"}
      <ActivityPage {xp} {totalCleans} {history} {lastReport} />
    {/if}
  </div>

  <footer class="statusbar" aria-live="polite">
    <span class:busy={busy} class:done={status.kind === "done"} class="status-dot" aria-hidden="true"></span>
    <span class="status-text">{status.text}</span>
    <span class="status-accessory">{statusAccessory}</span>
  </footer>
</main>
