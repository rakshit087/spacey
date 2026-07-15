import {
  PLANT_PARAMS,
  finalStageTrunk,
  finalStageWidth,
  grownPlantParams,
  interpolate,
  stageInfo,
} from "../domain/plant-growth.js";

// Spacey frontend.
//
// The scene is a static pixel illustration rendered to a small offscreen
// buffer, re-drawn only when something actually changes (xp, status, page,
// or a resize) — except for the plant, which gets a very subtle, low-fps
// wind sway. The sky/hills/ground are cached in their own buffer so each
// sway tick only has to re-run the (cheap) branch recursion.

let sceneCanvas;
let plantWell;
let visCtx;
let currentXp = 0;
let currentNight = false;
let currentVisible = false;

// --- pixel grid setup ------------------------------------------------------

const SCENE_W = 240;
const SCENE_H = 160;
const GROUND_Y = 118;
const MAX_SCALE = 6;

const offscreen = document.createElement("canvas");
offscreen.width = SCENE_W;
offscreen.height = SCENE_H;
const offCtx = offscreen.getContext("2d");

// Sky/hills/ground never change at runtime, so they're rendered once into
// this cache; each animated frame just blits it back before drawing the
// (swaying) plant on top. Invalidated when the system appearance flips.
const bgCanvas = document.createElement("canvas");
bgCanvas.width = SCENE_W;
bgCanvas.height = SCENE_H;
const bgCtx = bgCanvas.getContext("2d");
let bgReady = false;

// Late-afternoon golden hour: a cool sky up top falling to warm gold at the
// horizon, three hill ranges receding into haze, and low sunlight catching the
// tips of the grass. The warm/cool contrast is what makes it read as *light*
// rather than as a beige wash.
const DAY_SCENE = {
  sky: ["#6da6c4", "#8dbccd", "#b2d0d2", "#d5e1c8", "#eddfb7", "#f8e6bd"],
  sunCore: "#fff6dc",
  sunGlow: "#fbe3a6",
  sunHaze: "#f6d191",
  cloudLit: "#fff7e7",
  cloudMid: "#f2e1c6",
  cloudShadow: "#dbc6a8",
  hillFar: "#a9c4c6",
  hillMid: "#7fa382",
  hillNear: "#5c8a59",
  // The foreground is meadow, not a soil cross-section — the field recedes
  // toward the viewer, deepening as it comes forward.
  field: ["#5f8c4c", "#537f44", "#48713d", "#3d6236"],
  fieldSpeck: "#6f9b57",
  soilDark: "#6a5943",
  soil: "#836f52",
  grass: "#4e7c44",
  grassLight: "#6d9b55",
  grassTip: "#aac56c",
  pebble: "#9b8c71",
  flower: "#e8b24c",
  spark: null,
};

const DAY_PLANT = {
  trunk: ["#6b5638", "#5e4b31", "#52412a", "#463824"],
  leaf: ["#3e7340", "#4f8a47", "#65a254", "#8cbf66"],
};

// The scene follows the system appearance the same way the chrome does — a
// dark-mode app that keeps a bright daylit panel in the middle of the window
// reads as an embedded web page, not as part of the app. Night is the same
// countryside after sunset: deep indigo, a warm moon, and fireflies.
const NIGHT_SCENE = {
  sky: ["#131c33", "#1b2742", "#25334f", "#33415c", "#4c5469", "#6d6675"],
  sunCore: "#f6ecca",
  sunGlow: "#c3b995",
  // Kept close to the night sky so the moon gets a soft halo rather than the
  // hard grey ring a high-contrast haze colour produces.
  sunHaze: "#414a63",
  cloudLit: "#404c66",
  cloudMid: "#333d54",
  cloudShadow: "#283043",
  hillFar: "#2b3651",
  hillMid: "#233044",
  hillNear: "#1b2735",
  field: ["#23412d", "#1e3827", "#192f21", "#152a1d"],
  fieldSpeck: "#2c4c35",
  soilDark: "#231e18",
  soil: "#2f281f",
  grass: "#25412f",
  grassLight: "#2f5138",
  grassTip: "#3d6644",
  pebble: "#37403a",
  flower: "#6f5b3b",
  spark: "#f5d97a", // fireflies
  sparkHalo: "#8f7a44", // their bloom, dim enough to read as glow not as a cross
};

const NIGHT_PLANT = {
  trunk: ["#3a2f22", "#332a1e", "#2c241a", "#251e16"],
  leaf: ["#22452e", "#2b5537", "#356542", "#457a4f"],
};

let PALETTE = DAY_SCENE;
let PLANT_PALETTE = DAY_PLANT;

function syncPalette(night) {
  PALETTE = night ? NIGHT_SCENE : DAY_SCENE;
  PLANT_PALETTE = night ? NIGHT_PLANT : DAY_PLANT;
  bgReady = false;
  cloudSprites = null; // clouds are pre-rendered, so they must be re-inked
}

// --- deterministic PRNG (mulberry32) ---------------------------------------

function mulberry32(seed) {
  let a = seed >>> 0;
  return function () {
    a = (a + 0x6d2b79f5) | 0;
    let t = Math.imul(a ^ (a >>> 15), 1 | a);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

function hash01(n) {
  const x = Math.sin(n * 127.1) * 43758.5453;
  return x - Math.floor(x);
}

// --- wind -------------------------------------------------------------------
//
// One wind, felt by everything. Two slow out-of-phase oscillators give gusts
// that swell and die away instead of a metronome, and a traveling wave carries
// each gust left-to-right across the field, so a ripple visibly crosses the
// grass and then reaches the plant a moment later. The clouds, the grass and
// every branch all read from this — that shared source is what makes the scene
// feel like one place with weather in it rather than three separate loops.
function windAt(time, x) {
  const gust = Math.sin(time * 0.00042) * 0.55 + Math.sin(time * 0.00097 + 2.1) * 0.45;
  const travel = Math.sin(x * 0.075 - time * 0.0032);
  return gust * (0.55 + 0.45 * travel);
}

// A gentle, per-branch wobble on top of the wind. Each branch gets its own
// phase (from its position) so the plant doesn't flutter as one rigid piece;
// both are applied to the angle *before* recursing, so they compound toward the
// tips — like a real tree, the trunk barely moves and the outer leaves sway
// the most.
function branchSway(time, depth, seedX, seedY) {
  const phase = hash01(seedX * 12.9898 + seedY * 78.233 + depth * 4.11) * Math.PI * 2;
  const speed = 0.0007 + depth * 0.00012;
  const flutter = Math.sin(time * speed + phase) * 0.008;
  return flutter + windAt(time, seedX) * 0.012;
}

// --- plant growth model ----------------------------------------------------

function drawPixelLine(ctx, x0, y0, x1, y1, thickness, color) {
  x0 = Math.round(x0);
  y0 = Math.round(y0);
  x1 = Math.round(x1);
  y1 = Math.round(y1);
  const w = Math.max(1, Math.round(thickness));
  const half = Math.floor(w / 2);
  const dx = Math.abs(x1 - x0);
  const sx = x0 < x1 ? 1 : -1;
  const dy = -Math.abs(y1 - y0);
  const sy = y0 < y1 ? 1 : -1;
  let err = dx + dy;
  let x = x0;
  let y = y0;

  ctx.fillStyle = color;
  for (;;) {
    ctx.fillRect(x - half, y - half, w, w);
    if (x === x1 && y === y1) break;
    const e2 = 2 * err;
    if (e2 >= dy) {
      err += dy;
      x += sx;
    }
    if (e2 <= dx) {
      err += dx;
      y += sy;
    }
  }
}

function drawLeafCluster(ctx, x, y, rng, leafCountRange, radius) {
  const count = Math.max(1, Math.round(interpolate(leafCountRange[0], leafCountRange[1], rng())));

  if (count <= 2) {
    // seedling case: exactly two symmetric leaves, not a random scatter
    const angles = count === 2 ? [Math.PI / 2 + 0.7, Math.PI / 2 - 0.7] : [Math.PI / 2];
    for (const a of angles) {
      const px = Math.round(x + Math.cos(a) * radius);
      const py = Math.round(y - Math.sin(a) * radius);
      ctx.fillStyle = PLANT_PALETTE.leaf[Math.floor(rng() * PLANT_PALETTE.leaf.length)];
      ctx.fillRect(px, py, 2, 2);
    }
    return;
  }

  for (let i = 0; i < count; i++) {
    const a = rng() * Math.PI * 2;
    const r = rng() * radius;
    const px = Math.round(x + Math.cos(a) * r);
    const py = Math.round(y - Math.sin(a) * r * 0.7 - radius * 0.3);
    ctx.fillStyle = PLANT_PALETTE.leaf[Math.floor(rng() * PLANT_PALETTE.leaf.length)];
    const size = rng() < 0.5 ? 1 : 2;
    ctx.fillRect(px, py, size, size);
  }
}

function growBranch(ctx, rng, params, node, time) {
  const { x, y, angle, length, width, depth } = node;
  const swayedAngle = angle + branchSway(time, depth, x, y);
  const x2 = x + Math.cos(swayedAngle) * length;
  const y2 = y - Math.sin(swayedAngle) * length;

  const trunkColor = PLANT_PALETTE.trunk[Math.min(depth, PLANT_PALETTE.trunk.length - 1)];
  drawPixelLine(ctx, x, y, x2, y2, width, trunkColor);

  if (depth >= params.maxDepth) {
    drawLeafCluster(ctx, x2, y2, rng, params.leafCount, params.leafRadius);
    return;
  }

  const spread = params.branchSpread * (1 - depth * 0.08);
  const jitter = (rng() - 0.5) * 0.3;
  const nextLength = length * params.lengthDecay;
  const nextWidth = Math.max(1, width * params.widthDecay);
  const twoChildren = depth === 0 || rng() < 0.72;

  if (twoChildren) {
    growBranch(
      ctx,
      rng,
      params,
      {
        x: x2,
        y: y2,
        angle: swayedAngle + spread + jitter,
        length: nextLength,
        width: nextWidth,
        depth: depth + 1,
      },
      time
    );
    growBranch(
      ctx,
      rng,
      params,
      {
        x: x2,
        y: y2,
        angle: swayedAngle - spread + jitter,
        length: nextLength,
        width: nextWidth,
        depth: depth + 1,
      },
      time
    );
  } else {
    growBranch(
      ctx,
      rng,
      params,
      {
        x: x2,
        y: y2,
        angle: swayedAngle + jitter * 1.4,
        length: nextLength,
        width: nextWidth,
        depth: depth + 1,
      },
      time
    );
  }
}

function drawPlant(ctx, xp, baseX, baseY, time) {
  const { index, t, growth } = stageInfo(xp);
  const isFinalStage = index === PLANT_PARAMS.length - 1;
  const base = PLANT_PARAMS[index];
  const params = isFinalStage ? grownPlantParams(base, growth) : base;
  const extraDepth = params.maxDepth - base.maxDepth;

  // Seeded by stage (and, past the final stage, by depth level) so topology
  // is stable between growth ticks and doesn't jitter with every byte
  // cleaned — it only reshuffles on an actual level-up. Length/width still
  // grow continuously: via `t` before the final stage, and asymptotically
  // via `growth` after it.
  const rng = mulberry32(1000 + index * 7919 + extraDepth * 104729);

  const trunkLen = isFinalStage ? finalStageTrunk(base, growth) : interpolate(base.trunk[0], base.trunk[1], t);
  const trunkWidth = Math.max(
    1,
    Math.round(isFinalStage ? finalStageWidth(base, growth) : interpolate(base.width[0], base.width[1], t))
  );

  growBranch(
    ctx,
    rng,
    params,
    {
      x: baseX,
      y: baseY,
      angle: Math.PI / 2,
      length: trunkLen,
      width: trunkWidth,
      depth: 0,
    },
    time
  );
}

// --- static scene: sky, hills, ground --------------------------------------

const BAYER2 = [
  [0.25, 0.75],
  [1.0, 0.5],
];

function drawSky(ctx) {
  const bands = PALETTE.sky;
  for (let y = 0; y < GROUND_Y; y++) {
    const f = (y / GROUND_Y) * (bands.length - 1);
    const i0 = Math.min(bands.length - 2, Math.floor(f));
    const frac = f - i0;
    const row = BAYER2[y % 2];
    for (let x = 0; x < SCENE_W; x++) {
      const useSecond = frac >= row[x % 2];
      ctx.fillStyle = useSecond ? bands[i0 + 1] : bands[i0];
      ctx.fillRect(x, y, 1, 1);
    }
  }
}

// A filled circle rasterized on the pixel grid (row spans, not an arc path) so
// its edge stays blocky instead of anti-aliased into mush.
function pixelDisc(ctx, cx, cy, r, color) {
  ctx.fillStyle = color;
  const rr = r * r;
  for (let y = -r; y <= r; y++) {
    const span = Math.floor(Math.sqrt(Math.max(0, rr - y * y)));
    ctx.fillRect(Math.round(cx - span), Math.round(cy + y), span * 2 + 1, 1);
  }
}

const SUN = { x: 194, y: 34, r: 9 };

function drawSun(ctx) {
  pixelDisc(ctx, SUN.x, SUN.y, SUN.r + 7, PALETTE.sunHaze);
  pixelDisc(ctx, SUN.x, SUN.y, SUN.r + 3, PALETTE.sunGlow);
  pixelDisc(ctx, SUN.x, SUN.y, SUN.r, PALETTE.sunCore);
}

function drawStars(ctx) {
  ctx.fillStyle = PALETTE.sunCore;
  for (let i = 0; i < 44; i++) {
    const x = Math.floor(hash01(i * 17.3) * SCENE_W);
    const y = Math.floor(hash01(i * 5.9 + 3) * (GROUND_Y - 40));
    // Skip anything that would land in the moon's glow.
    if (Math.hypot(x - SUN.x, y - SUN.y) < SUN.r + 9) continue;
    ctx.fillRect(x, y, 1, 1);
  }
}

// Three ranges, each further one lighter and flatter. Atmospheric perspective
// is the whole trick: distance is haze, not scale.
const HILL_LAYERS = [
  { key: "hillFar", base: 30, amp: [7, 0.045], amp2: [4, 0.11], phase: 0.0 },
  { key: "hillMid", base: 20, amp: [9, 0.062], amp2: [4, 0.15], phase: 2.4 },
  { key: "hillNear", base: 11, amp: [7, 0.085], amp2: [3, 0.21], phase: 5.1 },
];

function drawHills(ctx) {
  for (const layer of HILL_LAYERS) {
    ctx.fillStyle = PALETTE[layer.key];
    for (let x = 0; x < SCENE_W; x++) {
      const h = Math.round(
        layer.base +
          layer.amp[0] * Math.sin(x * layer.amp[1] + layer.phase) +
          layer.amp2[0] * Math.sin(x * layer.amp2[1] + layer.phase * 1.7)
      );
      const y = GROUND_Y - h;
      ctx.fillRect(x, y, 1, GROUND_Y - y);
    }
  }
}

// --- clouds -----------------------------------------------------------------
//
// Each cloud is rasterized once into its own sprite and then blitted at a
// drifting offset — cheap enough to move every frame, and it keeps the shape
// from shimmering as it travels. Lighting is three stacked passes (shadow, body,
// lit) offset upward, which puts the sun on top of every cloud for free.
// `offset` is a fraction of the wrap span, so the clouds are already spread
// across the sky on the very first frame instead of all entering from the left.
const CLOUD_DEFS = [
  { seed: 11, y: 24, speed: 0.0026, scale: 1.0, offset: 0.08 },
  { seed: 27, y: 44, speed: 0.0039, scale: 0.8, offset: 0.44 },
  { seed: 43, y: 16, speed: 0.0018, scale: 1.15, offset: 0.66 },
  { seed: 59, y: 58, speed: 0.005, scale: 0.62, offset: 0.91 },
];

let cloudSprites = null;

function makeCloudSprite(def) {
  const rng = mulberry32(def.seed);
  const blobs = [];
  const count = 4 + Math.floor(rng() * 3);
  let cx = 0;
  let maxR = 0;

  for (let i = 0; i < count; i++) {
    // Fatter in the middle, tapering at both ends — a lozenge, not a lump.
    const t = i / (count - 1);
    const bulge = 1 - Math.abs(t - 0.5) * 1.3;
    const r = Math.max(3, Math.round((4 + rng() * 5) * bulge * def.scale));
    cx += r * 0.85;
    blobs.push({ x: cx, y: -Math.round(rng() * 3 * def.scale), r });
    cx += r * 0.55;
    maxR = Math.max(maxR, r);
  }

  const pad = 4;
  const w = Math.ceil(cx + maxR + pad * 2);
  const h = Math.ceil(maxR * 2 + pad * 2 + 4);
  const sprite = document.createElement("canvas");
  sprite.width = w;
  sprite.height = h;
  const sctx = sprite.getContext("2d");
  sctx.imageSmoothingEnabled = false;

  const originY = h - pad - maxR;
  const passes = [
    { dy: 1, color: PALETTE.cloudShadow, dr: 0 },
    { dy: 0, color: PALETTE.cloudMid, dr: 0 },
    { dy: -2, color: PALETTE.cloudLit, dr: -1 },
  ];

  for (const pass of passes) {
    for (const blob of blobs) {
      const r = blob.r + pass.dr;
      if (r > 0) {
        pixelDisc(sctx, pad + blob.x, originY + blob.y + pass.dy, r, pass.color);
      }
    }
  }

  return { canvas: sprite, w, h, y: def.y, speed: def.speed, offset: def.offset };
}

function drawClouds(ctx, time) {
  if (!cloudSprites) {
    cloudSprites = CLOUD_DEFS.map(makeCloudSprite);
  }
  for (const cloud of cloudSprites) {
    // Wrap on a span wider than the scene so a cloud slides fully off one edge
    // before reappearing at the other.
    const span = SCENE_W + cloud.w;
    const drift = time * cloud.speed + cloud.offset * span;
    ctx.drawImage(cloud.canvas, Math.round((drift % span) - cloud.w), cloud.y);
  }
}

// --- ground ------------------------------------------------------------------

// The foreground meadow. Dithered bands deepen toward the bottom of the frame
// so the field reads as receding toward the viewer, and the plant gets its own
// small patch of turned earth to be rooted in.
function drawField(ctx) {
  const bands = PALETTE.field;
  const depth = SCENE_H - GROUND_Y;

  for (let y = GROUND_Y; y < SCENE_H; y++) {
    const f = ((y - GROUND_Y) / depth) * (bands.length - 1);
    const i0 = Math.min(bands.length - 2, Math.floor(f));
    const frac = f - i0;
    const row = BAYER2[y % 2];
    for (let x = 0; x < SCENE_W; x++) {
      ctx.fillStyle = frac >= row[x % 2] ? bands[i0 + 1] : bands[i0];
      ctx.fillRect(x, y, 1, 1);
    }
  }

  ctx.fillStyle = PALETTE.fieldSpeck;
  for (let i = 0; i < 60; i++) {
    const x = Math.floor(hash01(i * 12.9) * SCENE_W);
    const y = GROUND_Y + 2 + Math.floor(hash01(i * 7.3 + 1) * (depth - 4));
    ctx.fillRect(x, y, 1 + Math.floor(hash01(i * 3.1) * 2), 1);
  }

  ctx.fillStyle = PALETTE.flower;
  for (let i = 0; i < 7; i++) {
    const x = Math.floor(hash01(i * 21.7 + 5) * SCENE_W);
    const y = GROUND_Y + 3 + Math.floor(hash01(i * 4.4 + 9) * (depth - 8));
    ctx.fillRect(x, y, 1, 1);
  }

  // (No mound of earth under the plant: at this scale any patch of soil dark
  // enough to read as earth outweighs the seedling it's supposed to be cradling.
  // The plant grows straight out of the meadow instead.)
}

// Grass is redrawn every frame: each blade leans by the local wind, so gusts
// travel visibly across the field. Sunlit tips and the odd flower catch the
// light at the top of the taller blades.
function drawGrass(ctx, time) {
  for (let x = 0; x < SCENE_W; x++) {
    const tuft = hash01(x * 3.7);
    const h = 3 + Math.floor(tuft * 4);
    const lean = Math.round(windAt(time, x) * h * 0.5);
    const tipX = x + lean;
    const tipY = GROUND_Y - h;

    drawPixelLine(ctx, x, GROUND_Y - 1, tipX, tipY, 1, tuft > 0.5 ? PALETTE.grassLight : PALETTE.grass);

    if (tuft > 0.72) {
      ctx.fillStyle = PALETTE.grassTip;
      ctx.fillRect(tipX, tipY, 1, 1);
    }
    if (tuft > 0.965) {
      ctx.fillStyle = PALETTE.flower;
      ctx.fillRect(tipX, tipY - 1, 1, 1);
    }
  }
}

// Night only. Slow drift plus a soft blink — the one thing in the scene that
// isn't driven by the wind, because fireflies don't care about it.
function drawFireflies(ctx, time) {
  if (!PALETTE.spark) return;

  for (let i = 0; i < 8; i++) {
    const blink = Math.sin(time * 0.0016 + i * 1.7);
    if (blink < 0.1) continue;

    const x = Math.round(
      24 + hash01(i * 5.1) * (SCENE_W - 48) + Math.sin(time * 0.0004 + i) * 9
    );
    const y = Math.round(
      GROUND_Y - 10 - hash01(i * 9.3) * 26 + Math.cos(time * 0.00031 + i * 2) * 6
    );

    // The bloom goes down in a dimmer colour than the core: at full brightness
    // four equal pixels around a fifth just draw a plus sign, not a glow.
    if (blink > 0.75) {
      ctx.fillStyle = PALETTE.sparkHalo;
      ctx.fillRect(x - 1, y, 1, 1);
      ctx.fillRect(x + 1, y, 1, 1);
      ctx.fillRect(x, y - 1, 1, 1);
      ctx.fillRect(x, y + 1, 1, 1);
    }

    ctx.fillStyle = PALETTE.spark;
    ctx.fillRect(x, y, 1, 1);
  }
}

// Sky, sun/stars, hills and soil never change at runtime, so they're baked once
// into bgCanvas. Clouds, grass, fireflies and the plant are the moving parts and
// get drawn fresh over that blit each frame.
function renderBackground() {
  bgCtx.imageSmoothingEnabled = false;
  drawSky(bgCtx);
  if (PALETTE.spark) {
    drawStars(bgCtx);
  }
  drawSun(bgCtx);
  drawHills(bgCtx);
  drawField(bgCtx);
  bgReady = true;
}

function renderScene(time = 0) {
  if (!bgReady) {
    renderBackground();
  }
  offCtx.imageSmoothingEnabled = false;
  offCtx.clearRect(0, 0, SCENE_W, SCENE_H);
  offCtx.drawImage(bgCanvas, 0, 0);
  drawClouds(offCtx, time);
  drawGrass(offCtx, time);
  drawPlant(offCtx, currentXp, Math.round(SCENE_W / 2), GROUND_Y, time);
  drawFireflies(offCtx, time);
  rescale();
}

// --- plant sway animation loop ----------------------------------------------
//
// Deliberately low-fps (not requestAnimationFrame-every-tick) to keep the
// cozy, stop-motion pixel-art feel and avoid burning CPU on an idle window.
const SWAY_FRAME_INTERVAL = 1000 / 12;
let swayRafId = null;
let swayRunning = false;
let swayLastFrame = 0;

function swayTick(now) {
  if (!swayRunning) return;
  if (now - swayLastFrame >= SWAY_FRAME_INTERVAL) {
    swayLastFrame = now;
    renderScene(now);
  }
  swayRafId = requestAnimationFrame(swayTick);
}

function startSway() {
  if (swayRunning) return;
  swayRunning = true;
  swayRafId = requestAnimationFrame(swayTick);
}

function stopSway() {
  swayRunning = false;
  if (swayRafId !== null) {
    cancelAnimationFrame(swayRafId);
    swayRafId = null;
  }
}

function syncSway() {
  if (currentVisible && !document.hidden) {
    startSway();
  } else {
    stopSway();
  }
}

// Sizes the canvas to the largest whole-number multiple of the 240x160 scene
// that fits its container. Snapping to an integer scale is what keeps the art
// crisp — a fractional scale makes some source pixels 2px wide and others 3px,
// which is exactly the mushy, "stretched screenshot" look we don't want.
function rescale() {
  if (!sceneCanvas || !plantWell || !visCtx) return;

  const dpr = Math.max(1, Math.min(2, window.devicePixelRatio || 1));

  // Measure the *content* box: clientWidth/Height still include padding, and
  // counting it as usable space picks a scale one step too big and overflows.
  const style = getComputedStyle(plantWell);
  const boxW =
    plantWell.clientWidth - parseFloat(style.paddingLeft) - parseFloat(style.paddingRight);
  const boxH =
    plantWell.clientHeight - parseFloat(style.paddingTop) - parseFloat(style.paddingBottom);

  const available = Math.min(boxW / SCENE_W, boxH / SCENE_H);
  const scale = Math.max(1, Math.min(MAX_SCALE, Math.floor(available)));

  const cssW = SCENE_W * scale;
  const cssH = SCENE_H * scale;
  sceneCanvas.style.width = `${cssW}px`;
  sceneCanvas.style.height = `${cssH}px`;

  const bufferW = Math.round(cssW * dpr);
  const bufferH = Math.round(cssH * dpr);
  if (sceneCanvas.width !== bufferW || sceneCanvas.height !== bufferH) {
    sceneCanvas.width = bufferW;
    sceneCanvas.height = bufferH;
  }

  visCtx.imageSmoothingEnabled = false;
  visCtx.clearRect(0, 0, sceneCanvas.width, sceneCanvas.height);
  visCtx.drawImage(offscreen, 0, 0, SCENE_W, SCENE_H, 0, 0, sceneCanvas.width, sceneCanvas.height);
}

/**
 * Mounts the imperative canvas renderer behind a small lifecycle-safe API.
 * Svelte owns when the scene exists; this module owns pixel rendering only.
 */
export function mountPlantScene(canvas, container) {
  sceneCanvas = canvas;
  plantWell = container;
  visCtx = canvas.getContext("2d");

  if (!visCtx) {
    throw new Error("Canvas 2D rendering is unavailable");
  }

  const handleVisibilityChange = () => syncSway();
  const handleResize = () => currentVisible && rescale();
  const resizeObserver =
    typeof ResizeObserver === "undefined" ? null : new ResizeObserver(handleResize);

  document.addEventListener("visibilitychange", handleVisibilityChange);
  window.addEventListener("resize", handleResize);
  resizeObserver?.observe(container);

  return {
    update({ xp, night, visible }) {
      const paletteChanged = currentNight !== night;
      currentXp = xp;
      currentNight = night;
      currentVisible = visible;

      if (paletteChanged) syncPalette(night);
      if (visible) {
        renderScene();
        // The component can mount before its flex container has reached its
        // final size. Re-measure on the next frame as well as via the observer.
        requestAnimationFrame(handleResize);
      }
      syncSway();
    },
    destroy() {
      stopSway();
      document.removeEventListener("visibilitychange", handleVisibilityChange);
      window.removeEventListener("resize", handleResize);
      resizeObserver?.disconnect();
      sceneCanvas = undefined;
      plantWell = undefined;
      visCtx = undefined;
    },
  };
}
