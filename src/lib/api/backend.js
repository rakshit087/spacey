import { invoke, isTauri } from "@tauri-apps/api/core";
import { listen } from "@tauri-apps/api/event";

export const CLEAN_PROGRESS_EVENT = "clean-progress";

const mock = {
  history: [],
  lifetimeBytes: 0,
  totalCleans: 0,
  scan: null,
  onProgress: null,
};

function makeMockReport(dryRun) {
  const categories = [
    {
      name: "App caches",
      items: [
        { path: "/Users/dev/Library/Caches/com.example.app/blob-01.dat", bytes: 24_000_000 },
        { path: "/Users/dev/Library/Caches/com.example.app/blob-02.dat", bytes: 18_500_000 },
      ],
    },
    {
      name: "Developer tools",
      items: [
        { path: "/Users/dev/Library/Developer/Xcode/DerivedData/App-abc/x", bytes: 42_000_000 },
        { path: "/Users/dev/.npm/_cacache/index-v5/aa", bytes: 6_400_000 },
      ],
    },
    {
      name: "Browsers",
      items: [
        { path: "/Users/dev/Library/Caches/Google/Chrome/Cache/f_1", bytes: 12_100_000 },
      ],
    },
  ].map((category) => ({
    ...category,
    bytes: category.items.reduce((sum, item) => sum + item.bytes, 0),
    item_count: category.items.length,
  }));

  return {
    dry_run: dryRun,
    freed_bytes: categories.reduce((sum, category) => sum + category.bytes, 0),
    items_removed: categories.reduce((sum, category) => sum + category.item_count, 0),
    categories,
    warnings: [],
  };
}

const wait = (milliseconds) => new Promise((resolve) => setTimeout(resolve, milliseconds));

async function mockInvoke(command, args) {
  await wait(300);

  if (command === "get_state") {
    return {
      lifetime_bytes: mock.lifetimeBytes,
      total_cleans: mock.totalCleans,
      history: mock.history,
    };
  }

  if (command === "preview_clean") {
    mock.scan = makeMockReport(true);
    return mock.scan;
  }

  if (command !== "confirm_clean") {
    throw new Error(`Unknown backend command: ${command}`);
  }

  if (!mock.scan) {
    throw new Error("No active scan; run a fresh scan first");
  }

  const exclusions = new Set(args?.exclusions ?? []);
  const scan = mock.scan;
  const categories = scan.categories
    .map((category) => {
      const items = category.items.filter((item) => !exclusions.has(item.path));
      return {
        ...category,
        bytes: items.reduce((sum, item) => sum + item.bytes, 0),
        item_count: items.length,
        items,
      };
    })
    .filter((category) => category.item_count > 0);

  const report = {
    dry_run: false,
    freed_bytes: categories.reduce((sum, category) => sum + category.bytes, 0),
    items_removed: categories.reduce((sum, category) => sum + category.item_count, 0),
    categories,
    warnings: [],
  };

  let done = 0;
  let freedBytes = 0;
  for (const category of categories) {
    for (const item of category.items) {
      await wait(80);
      done += 1;
      freedBytes += item.bytes;
      mock.onProgress?.({
        done,
        total: report.items_removed,
        freed_bytes: freedBytes,
        category: category.name,
        path: item.path,
      });
    }
  }

  if (report.items_removed > 0) {
    mock.lifetimeBytes += report.freed_bytes;
    mock.totalCleans += 1;
    mock.history.push({
      date: new Date().toISOString().slice(0, 10),
      bytes: report.freed_bytes,
      categories: categories.map((category) => category.name),
    });
  }
  mock.scan = null;

  return {
    report,
    lifetime_bytes: mock.lifetimeBytes,
    total_cleans: mock.totalCleans,
    xp: mock.lifetimeBytes,
    history: mock.history,
  };
}

function call(command, args) {
  return isTauri() ? invoke(command, args) : mockInvoke(command, args);
}

export const getState = () => call("get_state");
export const previewClean = () => call("preview_clean");
export const confirmClean = (exclusions) => call("confirm_clean", { exclusions });
export const cancelPreview = () => {
  if (!isTauri()) {
    mock.scan = null;
    return Promise.resolve();
  }
  return invoke("cancel_clean");
};

export async function subscribeCleanProgress(handler) {
  if (isTauri()) {
    return listen(CLEAN_PROGRESS_EVENT, (event) => handler(event.payload));
  }

  mock.onProgress = handler;
  return () => {
    if (mock.onProgress === handler) mock.onProgress = null;
  };
}
