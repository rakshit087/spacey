<script>
  import { onMount } from "svelte";
  import {
    cancelPreview,
    confirmClean as confirmBackendClean,
    getState,
    previewClean,
    subscribeCleanProgress,
  } from "./lib/api/backend.js";
  import { checkForUpdate, downloadAndInstallUpdate, relaunchApp } from "./lib/api/updater.js";
  import Sidebar from "./lib/components/Sidebar.svelte";
  import Detail from "./lib/components/Detail.svelte";
  import { humanBytes, plural } from "./lib/domain/format.js";
  import { stageInfo } from "./lib/domain/plant-growth.js";

  const validThemes = new Set(["auto", "day", "night"]);

  let pane = $state("home");
  let xp = $state(0);
  let totalCleans = $state(0);
  let history = $state([]);
  let preview = $state(null);
  let excluded = $state(new Set());
  let lastReport = $state(null);
  let progress = $state(null);
  let status = $state({ kind: "loading", text: "Loading…" });
  let update = $state(null);
  let updatePhase = $state("idle");
  let updateProgress = $state(null);
  let updateError = $state("");
  let theme = $state(readTheme());
  let systemNight = $state(window.matchMedia("(prefers-color-scheme: dark)").matches);

  let busy = $derived(status.kind === "scanning" || status.kind === "cleaning");
  let night = $derived(theme === "night" || (theme === "auto" && systemNight));
  let growth = $derived(stageInfo(xp));
  let statusAccessory = $derived(
    growth.next ? `${humanBytes(growth.next.min - xp)} to ${growth.next.label}` : plural(totalCleans, "clean")
  );

  function readTheme() {
    const stored = document.documentElement.dataset.theme;
    return validThemes.has(stored) ? stored : "auto";
  }

  function setTheme(nextTheme) {
    if (!validThemes.has(nextTheme)) return;
    theme = nextTheme;
    document.documentElement.dataset.theme = nextTheme;
    try {
      localStorage.setItem("spacey.theme", nextTheme);
    } catch (error) {
      console.error("Could not save appearance preference", error);
    }
  }

  function setPathSelected(path, selected) {
    const next = new Set(excluded);
    if (selected) next.delete(path);
    else next.add(path);
    excluded = next;
  }

  function setPathsSelected(paths, selected) {
    const next = new Set(excluded);
    for (const path of paths) {
      if (selected) next.delete(path);
      else next.add(path);
    }
    excluded = next;
  }

  async function startScan() {
    status = { kind: "scanning", text: "Scanning for files that are safe to remove…" };
    preview = null;
    excluded = new Set();

    try {
      const report = await previewClean();
      if (!report.categories?.length) {
        status = {
          kind: "ready",
          text: report.warnings?.length
            ? `Scan warning: ${report.warnings[0]}`
            : "Nothing to clean — you're all tidy.",
        };
        return;
      }

      preview = report;
      status = {
        kind: "preview",
        text: `Found ${humanBytes(report.freed_bytes)} in ${plural(report.items_removed, "item")}${report.warnings?.length ? ` with ${plural(report.warnings.length, "warning")}` : ""}.`,
      };
    } catch (error) {
      console.error("Scan failed", error);
      status = { kind: "ready", text: "The scan couldn't finish. Try again." };
    }
  }

  async function confirmClean() {
    status = { kind: "cleaning", text: "Cleaning selected files…" };
    progress = null;
    let shownCategory = null;
    let unlisten;

    try {
      unlisten = await subscribeCleanProgress((nextProgress) => {
        progress = nextProgress;
        if (nextProgress.category !== shownCategory) {
          shownCategory = nextProgress.category;
          status = { kind: "cleaning", text: `Cleaning ${nextProgress.category}…` };
        }
      });

      const response = await confirmBackendClean([...excluded]);
      xp = response.xp;
      totalCleans = response.total_cleans;
      history = response.history;
      lastReport = response.report;
      preview = null;
      excluded = new Set();

      status = {
        kind: "done",
        text: response.persistence_warning
          ? `Freed ${humanBytes(response.report.freed_bytes)}, but ${response.persistence_warning}`
          : response.report.warnings?.length
            ? `Freed ${humanBytes(response.report.freed_bytes)} with ${plural(response.report.warnings.length, "warning")}.`
            : response.report.freed_bytes
              ? `Freed ${humanBytes(response.report.freed_bytes)} — your plant grew.`
              : "Nothing was removed.",
      };
    } catch (error) {
      console.error("Clean failed", error);
      status = { kind: "preview", text: "Cleaning didn't finish. Run a fresh scan and try again." };
      preview = null;
      excluded = new Set();
    } finally {
      unlisten?.();
      progress = null;
    }
  }

  async function cancelReview() {
    try {
      await cancelPreview();
    } catch (error) {
      console.error("Could not invalidate the scan", error);
    }
    preview = null;
    excluded = new Set();
    status = { kind: "ready", text: "Ready." };
  }

  function handleKeydown(event) {
    if (event.key === "Escape" && preview && !busy) {
      cancelReview();
      return;
    }
    if (event.metaKey && (event.key === "1" || event.key === "2")) {
      event.preventDefault();
      pane = event.key === "1" ? "home" : "stats";
    }
  }

  async function installUpdate() {
    if (!update || updatePhase === "downloading") return;

    updatePhase = "downloading";
    updateProgress = null;
    updateError = "";

    try {
      await downloadAndInstallUpdate(update, (event) => {
        if (event.event === "Started") {
          updateProgress = { downloaded: 0, total: event.data.contentLength ?? null };
        } else if (event.event === "Progress") {
          updateProgress = {
            downloaded: (updateProgress?.downloaded ?? 0) + event.data.chunkLength,
            total: updateProgress?.total ?? null,
          };
        }
      });
      updatePhase = "restarting";
      await relaunchApp();
    } catch (error) {
      console.error("Update installation failed", error);
      updateError = "Please try again later.";
      updatePhase = "error";
    }
  }

  onMount(() => {
    let mounted = true;
    const darkQuery = window.matchMedia("(prefers-color-scheme: dark)");
    const handleSystemTheme = (event) => (systemNight = event.matches);
    darkQuery.addEventListener("change", handleSystemTheme);

    getState()
      .then((persisted) => {
        if (!mounted) return;
        xp = persisted.lifetime_bytes ?? 0;
        totalCleans = persisted.total_cleans ?? 0;
        history = persisted.history ?? [];
      })
      .catch((error) => console.error("Failed to load saved state", error))
      .finally(() => {
        if (mounted) status = { kind: "ready", text: "Ready." };
      });

    checkForUpdate()
      .then((availableUpdate) => {
        if (!mounted || !availableUpdate) return;
        update = availableUpdate;
        updatePhase = "available";
      })
      .catch((error) => console.error("Update check failed", error));

    return () => {
      mounted = false;
      darkQuery.removeEventListener("change", handleSystemTheme);
    };
  });
</script>

<svelte:window onkeydown={handleKeydown} oncontextmenu={(event) => event.preventDefault()} />

<div class="window">
  <Sidebar
    {pane}
    {xp}
    {totalCleans}
    {theme}
    onSelect={(nextPane) => (pane = nextPane)}
    onThemeChange={setTheme}
  />
  <Detail
    {pane}
    {preview}
    {xp}
    {totalCleans}
    {history}
    {lastReport}
    {night}
    {status}
    {statusAccessory}
    {busy}
    {progress}
    {excluded}
    {update}
    phase={updatePhase}
    updateProgress={updateProgress}
    error={updateError}
    onScan={startScan}
    onTogglePath={setPathSelected}
    onTogglePaths={setPathsSelected}
    onCancel={cancelReview}
    onConfirm={confirmClean}
    onInstallUpdate={installUpdate}
    onDismissUpdate={() => (update = null)}
  />
</div>
