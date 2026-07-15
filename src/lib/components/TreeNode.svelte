<script>
  import { humanBytes } from "../domain/format.js";
  import { descendantPaths, sortedChildren, sortedFiles } from "../domain/file-tree.js";
  import TreeNode from "./TreeNode.svelte";

  let {
    node,
    categoryIndex,
    parentPath = "",
    depth = 0,
    excluded,
    openFolders,
    onTogglePath,
    onTogglePaths,
    onOpenChange,
  } = $props();

  let children = $derived(sortedChildren(node));
  let files = $derived(sortedFiles(node));
</script>

{#each children as child}
  {@const childPath = parentPath ? `${parentPath}/${child.name}` : child.name}
  {@const openKey = `${categoryIndex}:${childPath}`}
  {@const paths = descendantPaths(child)}
  {@const checkedCount = paths.filter((path) => !excluded.has(path)).length}
  <details
    class="tree-folder"
    open={openFolders.has(openKey)}
    ontoggle={(event) => onOpenChange(openKey, event.currentTarget.open)}
  >
    <summary class="row" style:padding-left={`${12 + depth * 14}px`}>
      <span class="row-lead">
        <span class="twisty">&#9654;</span>
        <input
          type="checkbox"
          class="folder-check"
          checked={checkedCount === paths.length}
          indeterminate={checkedCount > 0 && checkedCount < paths.length}
          onclick={(event) => event.stopPropagation()}
          onchange={(event) => onTogglePaths(paths, event.currentTarget.checked)}
          aria-label={`Select ${child.name}`}
        />
        <span class="row-name" title={child.name}>{child.name}</span>
      </span>
      <span class="row-items">{paths.length}</span>
      <span class="row-size">{humanBytes(child.bytes)}</span>
    </summary>
    <TreeNode
      node={child}
      {categoryIndex}
      parentPath={childPath}
      depth={depth + 1}
      {excluded}
      {openFolders}
      {onTogglePath}
      {onTogglePaths}
      {onOpenChange}
    />
  </details>
{/each}

{#each files as file}
  <label class="row" style:padding-left={`${27 + depth * 14}px`}>
    <span class="row-lead">
      <input
        type="checkbox"
        checked={!excluded.has(file.path)}
        onchange={(event) => onTogglePath(file.path, event.currentTarget.checked)}
      />
      <span class="row-name" title={file.name}>{file.name}</span>
    </span>
    <span class="row-items"></span>
    <span class="row-size">{humanBytes(file.bytes)}</span>
  </label>
{/each}
