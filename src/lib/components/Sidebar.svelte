<script>
  import { humanBytes, plural } from "../domain/format.js";
  import { stageInfo } from "../domain/plant-growth.js";

  let { pane, xp, totalCleans, theme, onSelect, onThemeChange } = $props();

  const themes = ["auto", "day", "night"];
  let growth = $derived(stageInfo(xp));
  let extraDepth = $derived(Math.floor(growth.growth / 3));
  let progress = $derived(growth.next ? growth.t : (growth.growth / 3) % 1);
  let accessory = $derived(
    growth.next
      ? `${humanBytes(growth.next.min - xp)} to ${growth.next.label}`
      : plural(totalCleans, "clean")
  );

  function handleThemeKeydown(event) {
    const step = event.key === "ArrowRight" ? 1 : event.key === "ArrowLeft" ? -1 : 0;
    if (!step) return;

    event.preventDefault();
    const next = themes[(themes.indexOf(theme) + step + themes.length) % themes.length];
    onThemeChange(next);
    event.currentTarget.parentElement.querySelector(`[data-theme="${next}"]`)?.focus();
  }
</script>

<aside class="sidebar" data-tauri-drag-region>
  <div class="sidebar-titlebar" data-tauri-drag-region>
    <span class="wordmark">SPACEY</span>
  </div>

  <nav class="source-list" aria-label="Views">
    <button
      class:selected={pane === "home"}
      class="source-row"
      onclick={() => onSelect("home")}
      aria-current={pane === "home" ? "page" : undefined}
    >
      <svg class="source-icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M8 2.2v11.6M8 6.6 5 4.4M8 6.6l3-2.2M8 10.2l-3.4-2.4M8 10.2l3.4-2.4" /></svg>
      <span>Cleaner</span>
    </button>
    <button
      class:selected={pane === "stats"}
      class="source-row"
      onclick={() => onSelect("stats")}
      aria-current={pane === "stats" ? "page" : undefined}
    >
      <svg class="source-icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M3 13V7.5M6.3 13V3.6M9.7 13V9.2M13 13V5.8" /></svg>
      <span>Activity</span>
    </button>
  </nav>

  <div class="sidebar-footer">
    <div class="stage-row">
      <span class="stage-name">{growth.stage.label}</span>
      <span class="stage-xp">LV{growth.index + 1 + extraDepth}</span>
    </div>
    <div
      class="meter"
      role="progressbar"
      aria-label="Progress to next stage"
      aria-valuemin="0"
      aria-valuemax="100"
      aria-valuenow={Math.round(progress * 100)}
    >
      <div class="meter-fill" style:width={`${Math.round(progress * 100)}%`}></div>
    </div>
    <div class="stage-detail">{humanBytes(xp)} freed</div>

    <div class="appearance" role="radiogroup" aria-label="Appearance">
      <button onkeydown={handleThemeKeydown} class="segment" data-theme="auto" role="radio" aria-checked={theme === "auto"} tabindex={theme === "auto" ? 0 : -1} title="Match System" onclick={() => onThemeChange("auto")}><span class="sr-only">Auto</span><svg class="segment-icon" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="5.6" /><path d="M8 2.4a5.6 5.6 0 0 1 0 11.2z" fill="currentColor" stroke="none" /></svg></button>
      <button onkeydown={handleThemeKeydown} class="segment" data-theme="day" role="radio" aria-checked={theme === "day"} tabindex={theme === "day" ? 0 : -1} title="Day" onclick={() => onThemeChange("day")}><span class="sr-only">Day</span><svg class="segment-icon" viewBox="0 0 16 16" aria-hidden="true"><circle cx="8" cy="8" r="3.2" /><path d="M8 1.4v1.5M8 13.1v1.5M1.4 8h1.5M13.1 8h1.5M3.3 3.3l1.1 1.1M11.6 11.6l1.1 1.1M12.7 3.3l-1.1 1.1M4.4 11.6l-1.1 1.1" /></svg></button>
      <button onkeydown={handleThemeKeydown} class="segment" data-theme="night" role="radio" aria-checked={theme === "night"} tabindex={theme === "night" ? 0 : -1} title="Night" onclick={() => onThemeChange("night")}><span class="sr-only">Night</span><svg class="segment-icon" viewBox="0 0 16 16" aria-hidden="true"><path d="M13.2 9.7A5.7 5.7 0 0 1 6.3 2.8a5.7 5.7 0 1 0 6.9 6.9z" /></svg></button>
    </div>

    <span class="sr-only" aria-live="polite">{accessory}</span>
  </div>
</aside>
