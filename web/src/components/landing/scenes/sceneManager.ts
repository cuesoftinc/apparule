// Connects the scene canvases to scroll (spec C85 §1.5, §1.8). No three.js
// here: the engine (and three, the body model and the textures) load only
// when a scene is within one viewport. One renderer serves every canvas,
// draws only the stages within one viewport of the screen, and only when the
// scroll position, size or theme changed; phones draw at most 30 frames a
// second. Scene time holds in the first and last 4% of the track and eases
// between over the part of each scene's timeline where something moves, so
// every 10% of a track changes the picture (§1.8), followed by critically
// damped smoothing with a 100 ms time constant.
import { webglAvailable } from "@/components/body-viewer/webgl";
import type { Engine } from "./engine";
import {
  clamp01,
  lerp,
  segment,
  smooth,
  trackProgress,
  type SceneId,
} from "./scene-math";
import { claimGl, dropGl, type GlHolder } from "../gl-slot";
import { whenScrollQuiet } from "./quiet";
import { STILL_LAYOUT } from "../motion/env";
import { freshImport } from "@/lib/fresh-import";
import { landingAsset } from "@/lib/landing-asset";

export type SurfaceStatus = "loading" | "ready" | "unavailable";

export interface Surface {
  id: SceneId;
  /** The element holding the stage and the scrub distance under it. */
  track: HTMLElement;
  /** The pinned element that hugs the card. */
  stage: HTMLElement;
  canvas: HTMLCanvasElement;
  onStatus(status: SurfaceStatus): void;
  /** The canvas holds a drawn frame. */
  onFrame?(): void;
}

export const SCENE_ASSETS = {
  model: landingAsset("/landing/models/chosen.glb"),
  modelMan: landingAsset("/landing/models/chosen-man.glb"),
  hdri: landingAsset("/landing/models/studio.hdr"),
  fabric: landingAsset("/landing/models/ankara-print.webp"),
  garmentModel: landingAsset("/landing/models/garment-drape.glb"),
  garmentMotion: landingAsset("/landing/models/garment-motion.bin"),
  garmentSketch: landingAsset("/landing/models/garment-sketch.webp"),
  photoFront: landingAsset("/landing/models/photo-front.jpg"),
  photoSide: landingAsset("/landing/models/photo-side.jpg"),
  manFront: landingAsset("/landing/models/photo-man-front.jpg"),
  manSide: landingAsset("/landing/models/photo-man-side.jpg"),
} as const;

interface Live {
  surface: Surface;
  visible: boolean;
  current: number;
  velocity: number;
  target: number;
  dirty: boolean;
  drawn: boolean;
}

/** Time constant of the smoothing, in seconds. */
export const SMOOTHING_S = 0.1;
/** Phones (under 744) draw at most this often. */
const PHONE_FRAME_MS = 1000 / 30;
const PHONE_QUERY = "(width < 744px)";

/**
 * The part of each scene's timeline where the picture changes: the garment
 * scene holds its sketch until 0.16 and its turn ends at 0.99; the body scene
 * is laid out by 0.95. The track spends all its travel inside it.
 */
export const SCENE_WINDOWS: Record<SceneId, readonly [number, number]> = {
  garment: [0.19, 0.99],
  body: [0, 0.95],
};

/**
 * Scene time of a track progress: it holds in the first and last 4% and moves
 * across the scene's window between, half linear and half smoothstep, so the
 * ends ease in without a decile that barely moves (smoothstep alone covers
 * 1% of the scene in the first and last 10% of the track).
 */
export function sceneTime(progress: number, id: SceneId): number {
  const u = segment(progress, 0.04, 0.96);
  const [from, to] = SCENE_WINDOWS[id];
  return lerp(from, to, (u + smooth(u)) / 2);
}

/**
 * One step of critically damped smoothing toward `target` (exact for the
 * step, so it never overshoots from rest and never oscillates).
 */
export function damp(
  current: number,
  velocity: number,
  target: number,
  dt: number,
  timeConstant = SMOOTHING_S,
): { current: number; velocity: number } {
  const w = 1 / timeConstant;
  const decay = Math.exp(-w * dt);
  const offset = current - target;
  const k = velocity + w * offset;
  return {
    current: target + (offset + k * dt) * decay,
    velocity: (velocity - w * k * dt) * decay,
  };
}

/** Raw progress (0 to 1) of a track whose stage is pinned at its sticky top. */
export function sceneProgress(track: HTMLElement, stage: HTMLElement): number {
  const rect = track.getBoundingClientRect();
  return trackProgress(
    rect.top,
    rect.height,
    stage.offsetHeight,
    stickyTop(stage),
  );
}

/** The longest the engine's start, and each step of its build, waits for the page to stop scrolling. */
const START_WAIT_MS = 1500;
const STEP_WAIT_MS = 400;

const live = new Set<Live>();
let engine: Engine | null = null;
let loading: AbortController | null = null;
let failed = false;
let observer: IntersectionObserver | null = null;
let warm: IntersectionObserver | null = null;
let resizer: ResizeObserver | null = null;
let raf = 0;
let last = 0;
let frameMs = 0;
let teardown: (() => void) | null = null;
// The architecture map takes the page's one WebGL context while it draws;
// the scenes give theirs up then and start again when one comes back in view.
const glHolder: GlHolder = {
  release() {
    loading?.abort();
    loading = null;
    engine?.dispose();
    engine = null;
  },
};

function stickyTop(stage: HTMLElement): number {
  const value = parseFloat(getComputedStyle(stage).top);
  return Number.isFinite(value) ? value : 0;
}

const reducedQuery = () => matchMedia(STILL_LAYOUT);

/** The scene's time for a surface: the finished frame in the still layout, else where the scroll has it. */
function timeOf(surface: Surface): number {
  if (reducedQuery().matches) return SCENE_WINDOWS[surface.id][1];
  return sceneTime(sceneProgress(surface.track, surface.stage), surface.id);
}

function targetOf(item: Live): number {
  return timeOf(item.surface);
}

function sizeCanvas(item: Live) {
  if (!engine) return;
  const { canvas } = item.surface;
  const ratio = Math.min(window.devicePixelRatio || 1, engine.pixelRatio);
  const w = Math.max(2, Math.round(canvas.clientWidth * ratio));
  const h = Math.max(2, Math.round(canvas.clientHeight * ratio));
  if (canvas.width !== w || canvas.height !== h) {
    canvas.width = w;
    canvas.height = h;
    item.dirty = true;
  }
}

function frame(now: number) {
  raf = 0;
  if (!engine) return;
  if (frameMs > 0 && now - last < frameMs - 1) {
    schedule();
    return;
  }
  const dt = Math.min(0.1, (now - last) / 1000 || 0.016);
  last = now;
  let again = false;
  for (const item of live) {
    if (!item.visible) continue;
    sizeCanvas(item);
    item.target = targetOf(item);
    const offset = item.target - item.current;
    if (Math.abs(offset) > 0.0004 || Math.abs(item.velocity) > 0.004) {
      const next = damp(item.current, item.velocity, item.target, dt);
      item.current = next.current;
      item.velocity = next.velocity;
      if (
        Math.abs(item.target - item.current) <= 0.0004 &&
        Math.abs(item.velocity) <= 0.004
      ) {
        item.current = item.target;
        item.velocity = 0;
      }
      item.dirty = true;
      again = true;
    }
    if (!item.dirty) continue;
    item.dirty = false;
    const { canvas } = item.surface;
    const drew = engine.render(item.surface.id, clamp01(item.current), canvas);
    if (!drew) {
      // its programs still compile: drawn once the engine says it is ready
      item.dirty = true;
      continue;
    }
    if (!item.drawn && canvas.width >= 2 && canvas.height >= 2) {
      item.drawn = true;
      item.surface.onFrame?.();
    }
  }
  if (again) schedule();
}

function schedule() {
  if (!raf && engine) raf = requestAnimationFrame(frame);
}

function markAllDirty() {
  live.forEach((item) => {
    item.dirty = true;
  });
  schedule();
}

/** A scene is within a screen of the viewport: the visitor is about to see it, so its build may not wait longer. */
function scenesOnScreen(): boolean {
  for (const item of live) if (item.visible) return true;
  return false;
}

async function startEngine() {
  if (engine || loading || failed) return;
  const abort = new AbortController();
  loading = abort;
  claimGl(glHolder);
  try {
    // the engine's code and its models wait for a page that is not being scrolled, a moment at most
    await whenScrollQuiet(abort.signal, START_WAIT_MS, scenesOnScreen);
    const { createEngine } = await freshImport(() => import("./engine"));
    const lite = matchMedia(PHONE_QUERY).matches;
    const created = await createEngine({
      assets: SCENE_ASSETS,
      lite,
      onDirty: markAllDirty,
      signal: abort.signal,
      ready: () => whenScrollQuiet(abort.signal, STEP_WAIT_MS, scenesOnScreen),
    });
    if (abort.signal.aborted) {
      created.dispose();
      return;
    }
    engine = created;
    frameMs = lite ? PHONE_FRAME_MS : 0;
    loading = null;
    live.forEach((item) => {
      item.surface.onStatus("ready");
      item.dirty = true;
    });
    schedule();
  } catch (error) {
    loading = null;
    if (abort.signal.aborted) return;
    // reported, not swallowed: Datadog RUM records console errors, so a device that cannot draw the scenes says why
    console.error(
      `landing scenes: the 3D engine failed to start: ${
        error instanceof Error
          ? `${error.name}: ${error.message}`
          : String(error)
      }`,
    );
    failed = true;
    live.forEach((item) => item.surface.onStatus("unavailable"));
  }
}

function start() {
  const find = (el: Element) =>
    [...live].find((item) => item.surface.track === el);
  observer = new IntersectionObserver(
    (entries) => {
      let any = false;
      for (const entry of entries) {
        const item = find(entry.target);
        if (!item) continue;
        item.visible = entry.isIntersecting;
        if (entry.isIntersecting) {
          item.dirty = true;
          any = true;
        }
      }
      if (any) {
        void startEngine();
        schedule();
      }
    },
    { rootMargin: "100% 0px 100% 0px" },
  );
  // the engine and its models start six screens ahead of the first scene: a visitor scrolling down at reading pace
  // reaches the scenes after the build is done, and the first screens of the page load nothing of the 3D
  warm = new IntersectionObserver(
    (entries) => {
      if (entries.some((entry) => entry.isIntersecting)) void startEngine();
    },
    { rootMargin: "600% 0px 600% 0px" },
  );
  resizer = new ResizeObserver(markAllDirty);
  const onScroll = () => schedule();
  const onTheme = () => markAllDirty();
  const dark = matchMedia("(prefers-color-scheme: dark)");
  const motion = reducedQuery();
  const watch = new MutationObserver(onTheme);
  watch.observe(document.documentElement, {
    attributes: true,
    attributeFilter: ["data-theme"],
  });
  window.addEventListener("scroll", onScroll, { passive: true });
  window.addEventListener("resize", onTheme);
  dark.addEventListener("change", onTheme);
  motion.addEventListener("change", onTheme);
  teardown = () => {
    observer?.disconnect();
    warm?.disconnect();
    resizer?.disconnect();
    watch.disconnect();
    window.removeEventListener("scroll", onScroll);
    window.removeEventListener("resize", onTheme);
    dark.removeEventListener("change", onTheme);
    motion.removeEventListener("change", onTheme);
    cancelAnimationFrame(raf);
    raf = 0;
    observer = null;
    warm = null;
    resizer = null;
  };
}

/** Registers one scene canvas; returns its release. The last release disposes the renderer. */
export function registerSurface(surface: Surface): () => void {
  if (!webglAvailable()) {
    surface.onStatus("unavailable");
    return () => {};
  }
  if (failed) surface.onStatus("unavailable");
  else surface.onStatus(engine ? "ready" : "loading");
  const initial = timeOf(surface);
  const item: Live = {
    surface,
    visible: false,
    current: initial,
    velocity: 0,
    target: initial,
    dirty: true,
    drawn: false,
  };
  live.add(item);
  if (!teardown) start();
  observer?.observe(surface.track);
  warm?.observe(surface.track);
  resizer?.observe(surface.canvas);
  return () => {
    live.delete(item);
    observer?.unobserve(surface.track);
    warm?.unobserve(surface.track);
    resizer?.unobserve(surface.canvas);
    if (live.size === 0) {
      teardown?.();
      teardown = null;
      loading?.abort();
      loading = null;
      engine?.dispose();
      engine = null;
      dropGl(glHolder);
      failed = false;
    }
  };
}
