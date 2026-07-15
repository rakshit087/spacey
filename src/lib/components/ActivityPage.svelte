<script>
  import { humanBytes, plural } from "../domain/format.js";
  import { stageInfo } from "../domain/plant-growth.js";

  let { xp, totalCleans, history, lastReport } = $props();

  let currentStage = $derived(stageInfo(xp).stage);
  let growthRows = $derived.by(() => {
    let cumulative = 0;
    return history
      .map((entry) => {
        cumulative += entry.bytes;
        return { ...entry, stageLabel: stageInfo(cumulative).stage.label };
      })
      .reverse();
  });
  let mostRecent = $derived(history.at(-1));
</script>

<section class="pane stats selected">
  <h2 class="group-label">Most Recent Clean</h2>
  <div class="group">
    {#if lastReport}
      <div class="group-row">
        <span>Freed</span>
        <span class="value">{humanBytes(lastReport.freed_bytes)}</span>
        <span class="trailing">{plural(lastReport.items_removed, "item")}</span>
      </div>
      {#each lastReport.categories as category}
        <div class="group-row">
          <span>{category.name}</span>
          <span class="value">{humanBytes(category.bytes)}</span>
          <span class="trailing">{plural(category.item_count, "item")}</span>
        </div>
      {/each}
    {:else if mostRecent}
      <div class="group-row">
        <span class="date">{mostRecent.date}</span>
        <span>{mostRecent.categories.join(", ") || "—"}</span>
        <span class="value">{humanBytes(mostRecent.bytes)}</span>
      </div>
    {:else}
      <div class="group-row empty">Nothing cleaned yet.</div>
    {/if}
  </div>

  <h2 class="group-label">Lifetime</h2>
  <div class="group">
    <div class="group-row"><span>Total Freed</span><span class="value">{humanBytes(xp)}</span></div>
    <div class="group-row"><span>Total Cleans</span><span class="value">{totalCleans}</span></div>
    <div class="group-row"><span>Plant Stage</span><span class="value"><span class="stage-pill">{currentStage.label}</span></span></div>
  </div>

  <h2 class="group-label">Growth History</h2>
  <div class="group">
    {#if growthRows.length}
      {#each growthRows as row}
        <div class="group-row">
          <span class="date">{row.date}</span>
          <span>Cleaned {humanBytes(row.bytes)}</span>
          <span class="value"><span class="stage-pill">{row.stageLabel}</span></span>
        </div>
      {/each}
    {:else}
      <div class="group-row empty">No cleans yet — your plant is still a seedling.</div>
    {/if}
  </div>
</section>
