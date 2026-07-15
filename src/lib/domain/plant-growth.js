// Plant progression is shared by the renderer and the application chrome.
// Keep this file free of DOM and canvas code so stage rules have one owner.

const BYTE_MB = 1024 * 1024;
const BYTE_GB = 1024 * 1024 * 1024;

export const STAGES = [
  { key: "seedling", label: "Seedling", min: 0 },
  { key: "sprout", label: "Sprout", min: 500 * BYTE_MB },
  { key: "small", label: "Small Plant", min: 2.5 * BYTE_GB },
  { key: "branching", label: "Branching Plant", min: 10 * BYTE_GB },
  { key: "tree", label: "Full Tree", min: 50 * BYTE_GB },
];

export const PLANT_PARAMS = [
  { maxDepth: 0, trunk: [3, 6], width: [1, 1], leafCount: [2, 2], leafRadius: 2, branchSpread: 0.5, lengthDecay: 0.7, widthDecay: 0.75 },
  { maxDepth: 1, trunk: [7, 11], width: [1, 2], leafCount: [3, 5], leafRadius: 3, branchSpread: 0.6, lengthDecay: 0.68, widthDecay: 0.7 },
  { maxDepth: 2, trunk: [11, 16], width: [2, 2], leafCount: [4, 6], leafRadius: 3, branchSpread: 0.55, lengthDecay: 0.7, widthDecay: 0.72 },
  { maxDepth: 4, trunk: [15, 22], width: [2, 3], leafCount: [5, 7], leafRadius: 4, branchSpread: 0.5, lengthDecay: 0.72, widthDecay: 0.75 },
  { maxDepth: 6, trunk: [20, 30], width: [3, 4], leafCount: [6, 9], leafRadius: 5, branchSpread: 0.48, lengthDecay: 0.74, widthDecay: 0.78 },
];

export function stageInfo(xp) {
  let index = 0;
  for (let i = 0; i < STAGES.length; i += 1) {
    if (xp >= STAGES[i].min) index = i;
  }

  const stage = STAGES[index];
  const next = STAGES[index + 1];
  if (next) {
    const span = Math.max(1, next.min - stage.min);
    return { index, stage, next, t: Math.max(0, Math.min(1, (xp - stage.min) / span)), growth: 0 };
  }

  return { index, stage, next: null, t: 1, growth: Math.log2(1 + Math.max(0, xp - stage.min) / BYTE_GB) };
}

function asymptotic(value, maximum) {
  return maximum * (1 - 1 / (1 + value));
}

export function grownPlantParams(base, growth) {
  return {
    ...base,
    maxDepth: base.maxDepth + Math.min(8, Math.floor(growth / 3)),
    leafRadius: base.leafRadius + asymptotic(growth, 3),
    leafCount: [base.leafCount[0], base.leafCount[1] + asymptotic(growth, 4)],
    lengthDecay: base.lengthDecay + asymptotic(growth, 0.06),
    widthDecay: base.widthDecay + asymptotic(growth, 0.05),
  };
}

export function interpolate(start, end, progress) {
  return start + (end - start) * progress;
}

export function finalStageWidth(base, growth) {
  return base.width[1] + asymptotic(growth, 1.5);
}

export function finalStageTrunk(base, growth) {
  return base.trunk[1] + asymptotic(growth, 8);
}
