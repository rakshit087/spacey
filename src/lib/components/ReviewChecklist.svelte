<script>
  import { buildFileTree } from "../domain/file-tree.js";
  import { humanBytes, plural } from "../domain/format.js";
  import TreeNode from "./TreeNode.svelte";

  let { report, excluded, busy, progress, onTogglePath, onTogglePaths, onCancel, onConfirm } = $props();

  let openFolders = $state(new Set());
  let selected = $derived(
    report.categories.flatMap((category) => category.items).filter((item) => !excluded.has(item.path))
  );
  let selectedBytes = $derived(selected.reduce((sum, item) => sum + item.bytes, 0));
  let progressPercent = $derived(progress?.total ? Math.round((progress.done / progress.total) * 100) : 0);

  function setFolderOpen(key, open) {
    const next = new Set(openFolders);
    if (open) next.add(key);
    else next.delete(key);
    openFolders = next;
  }
</script>

<section class="pane review selected">
  <div class="outline-header">
    <span class="col-name">Name</span><span class="col-items">Items</span><span class="col-size">Size</span>
  </div>
  <div class="outline-body">
    {#each report.categories as category, categoryIndex}
      <div class="check-category">
        <div class="group-header">{category.name}</div>
        <TreeNode
          node={buildFileTree(category.items)}
          {categoryIndex}
          {excluded}
          {openFolders}
          {onTogglePath}
          {onTogglePaths}
          onOpenChange={setFolderOpen}
        />
      </div>
    {/each}
  </div>
  <div class="action-bar">
    {#if busy}
      <div
        class="clean-progress"
        role="progressbar"
        aria-valuemin="0"
        aria-valuemax="100"
        aria-valuenow={progressPercent}
      >
        <div class="clean-progress-track"><div class="clean-progress-fill" style:width={`${progressPercent}%`}></div></div>
        <span class="clean-progress-label">
          {progress ? `${progressPercent}% — ${humanBytes(progress.freed_bytes)} freed` : "Starting…"}
        </span>
      </div>
    {:else}
      <span class="selected-summary">
        {selected.length ? `${plural(selected.length, "item")} selected — ${humanBytes(selectedBytes)}` : "Nothing selected"}
      </span>
    {/if}
    <button class="btn" disabled={busy} onclick={onCancel}>Cancel</button>
    <button class="btn btn-default" disabled={busy || selected.length === 0} onclick={onConfirm}>
      {selected.length ? `Clean Up ${humanBytes(selectedBytes)}` : "Clean Up"}
    </button>
  </div>
</section>
