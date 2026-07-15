function newNode(name = "") {
  return { name, children: new Map(), files: [], bytes: 0, count: 0 };
}

export function buildFileTree(items) {
  const root = newNode();

  for (const item of items) {
    const parts = String(item.path).split("/").filter(Boolean);
    let node = root;
    node.bytes += item.bytes;
    node.count += 1;

    for (const part of parts.slice(0, -1)) {
      if (!node.children.has(part)) node.children.set(part, newNode(part));
      node = node.children.get(part);
      node.bytes += item.bytes;
      node.count += 1;
    }

    node.files.push({
      name: parts.at(-1) ?? item.path,
      path: item.path,
      bytes: item.bytes,
    });
  }

  return compressTree(root);
}

function compressTree(node) {
  const children = new Map();

  for (const child of node.children.values()) {
    compressTree(child);
    let merged = child;
    while (merged.files.length === 0 && merged.children.size === 1) {
      const only = merged.children.values().next().value;
      merged = { ...only, name: `${merged.name}/${only.name}` };
    }
    children.set(merged.name, merged);
  }

  node.children = children;
  return node;
}

export function descendantPaths(node) {
  const paths = node.files.map((file) => file.path);
  for (const child of node.children.values()) paths.push(...descendantPaths(child));
  return paths;
}

export function sortedChildren(node) {
  return [...node.children.values()].sort((left, right) => right.bytes - left.bytes);
}

export function sortedFiles(node) {
  return [...node.files].sort((left, right) => right.bytes - left.bytes);
}
