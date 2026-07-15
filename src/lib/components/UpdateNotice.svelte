<script>
  let { update, phase, progress, error, onInstall, onDismiss } = $props();

  let percent = $derived(
    progress?.total ? Math.min(100, Math.round((progress.downloaded / progress.total) * 100)) : null
  );
</script>

<section class="update-notice" aria-live="polite">
  <svg class="update-notice-icon" viewBox="0 0 16 16" aria-hidden="true">
    <path d="M8 1.8v7.1M5.2 6.2 8 9l2.8-2.8M2.5 10.8v2.7h11v-2.7" />
  </svg>
  <div class="update-notice-copy">
    <strong>Spacey {update.version} is ready</strong>
    {#if phase === "downloading"}
      <span>{percent === null ? "Downloading update…" : `Downloading update… ${percent}%`}</span>
    {:else if phase === "restarting"}
      <span>Installing update and restarting…</span>
    {:else if phase === "error"}
      <span>Couldn’t install the update. {error}</span>
    {:else}
      <span>Install it now and restart when it’s finished.</span>
    {/if}
    {#if phase === "downloading" && percent !== null}
      <span class="update-progress" aria-hidden="true"><span style:width={`${percent}%`}></span></span>
    {/if}
  </div>
  <div class="update-notice-actions">
    {#if phase === "available" || phase === "error"}
      <button class="btn btn-default" onclick={onInstall}>Update now</button>
      <button class="btn" onclick={onDismiss}>Later</button>
    {/if}
  </div>
</section>
