import assert from "node:assert/strict";
import test from "node:test";

import { humanBytes, plural } from "../src/lib/domain/format.js";
import { STAGES, stageInfo } from "../src/lib/domain/plant-growth.js";

test("humanBytes and plural format user-facing values", () => {
  assert.equal(humanBytes(0), "0 B");
  assert.equal(humanBytes(1_536), "1.5 KB");
  assert.equal(plural(1, "item"), "1 item");
  assert.equal(plural(2, "item"), "2 items");
});

test("stageInfo transitions at stage thresholds", () => {
  assert.equal(stageInfo(0).stage.key, "seedling");
  assert.equal(stageInfo(STAGES[1].min).stage.key, "sprout");
  assert.equal(stageInfo(STAGES.at(-1).min).next, null);
});
