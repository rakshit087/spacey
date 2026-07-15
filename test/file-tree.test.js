import assert from "node:assert/strict";
import test from "node:test";

import {
  buildFileTree,
  descendantPaths,
  sortedChildren,
  sortedFiles,
} from "../src/lib/domain/file-tree.js";

test("buildFileTree aggregates and compresses directory chains", () => {
  const tree = buildFileTree([
    { path: "/Users/dev/cache/app/a.bin", bytes: 20 },
    { path: "/Users/dev/cache/app/b.bin", bytes: 10 },
  ]);

  const child = sortedChildren(tree)[0];
  assert.equal(child.name, "Users/dev/cache/app");
  assert.equal(child.bytes, 30);
  assert.equal(child.count, 2);
  assert.deepEqual(sortedFiles(child).map((file) => file.name), ["a.bin", "b.bin"]);
});

test("descendantPaths returns every leaf path", () => {
  const items = [
    { path: "/tmp/cache/a", bytes: 1 },
    { path: "/tmp/cache/nested/b", bytes: 2 },
  ];
  const tree = buildFileTree(items);

  assert.deepEqual(new Set(descendantPaths(tree)), new Set(items.map((item) => item.path)));
});
