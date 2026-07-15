import assert from "node:assert/strict";
import test from "node:test";

import {
  cancelPreview,
  confirmClean,
  getState,
  previewClean,
} from "../src/lib/api/backend.js";

test("mock backend invalidates cancelled scans and records confirmed cleans", async () => {
  await previewClean();
  await cancelPreview();
  await assert.rejects(() => confirmClean([]), /No active scan/);

  const preview = await previewClean();
  const firstPath = preview.categories[0].items[0].path;
  const response = await confirmClean(
    preview.categories.flatMap((category) => category.items.map((item) => item.path)).filter((path) => path !== firstPath)
  );
  const state = await getState();

  assert.equal(response.report.items_removed, 1);
  assert.equal(response.report.categories[0].items[0].path, firstPath);
  assert.equal(response.total_cleans, 1);
  assert.equal(state.total_cleans, 1);
  assert.equal(state.lifetime_bytes, response.report.freed_bytes);
});
