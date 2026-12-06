// Connects the scene canvases to scroll. No three.js here: the engine (and
// three, the body model and the textures) load only when a scene is near the
// viewport. One renderer serves every canvas, draws only what is on screen
// and only when the scroll position, size or theme changed.
import { webglAvailable } from "@/components/body-viewer/webgl";
import type { Engine } from "./engine";
import { captionIndex, trackProgress, type SceneId } from "./scene-math";

export type SurfaceStatus = "loading" | "ready" | "unavailable";

export interface Surface {
  id: SceneId;
  /** The tall element whose scroll position plays the scene. */
  track: HTMLElement;
  canvas: HTMLCanvasElement;
  steps: readonly { at: number }[];
  onCaption(index: number): void;
  onStatus(status: SurfaceStatus): void;
}

export const SCENE_ASSETS = {
  model: "/landing/models/amara.glb",
  hdri: "/landing/models/studio.hdr",
  walk: "/landing/models/walk.json",
  fabric: "/landing/models/ankara-print.webp",
  photoFront: "/landing/models/photo-front.jpg",
  photoSide: "/landing/models/photo-side.jpg",
} as const;

interface Live {
  surface: Surface;
  visible: boolean;
  current: number;
  target: number;
  dirty: boolean;
  caption: number;
}

const live = new Set<Live>();
let engine: Engine | null = null;
let loading: AbortController | null = null;
let failed = false;
let observer: IntersectionObserver | null = null;
let resizer: ResizeObserver | null = null;
let raf = 0;
let last = 0;
let teardown: (() => void) | null = null;

const reducedQuery = () => matchMedia("(prefers-reduced-motion: reduce)");
const reduced = () => reducedQuery().matches;

function stickyTop(track: HTMLElement): number {
  const value = parseFloat(
    getComputedStyle(track).getPropertyValue("--landing-nav-h"),
  );
  return Number.isFinite(value) ? value : 84;
}

function targetOf(item: Live): number {
  if (reduced()) return 1;
  const rect = item.surface.track.getBoundingClientRect();
  return trackProgress(
    rect.top,
    rect.height,
    window.innerHeight,
    stickyTop(item.surface.track),
  );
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
  const dt = Math.min(0.1, (now - last) / 1000 || 0.016);
  last = now;
  let again = false;
  for (const item of live) {
    if (!item.visible) continue;
    sizeCanvas(item);
    item.target = targetOf(item);
    const delta = item.target - item.current;
    if (Math.abs(delta) > 0.0004) {
      item.current += delta * (1 - Math.exp(-dt / 0.085));
      if (Math.abs(item.target - item.current) < 0.0004)
        item.current = item.target;
      item.dirty = true;
      again = true;
    }
    if (!item.dirty) continue;
    item.dirty = false;
    engine.render(item.surface.id, item.current, item.surface.canvas);
    const index = captionIndex(item.surface.steps, item.current);
    if (index !== item.caption) {
      item.caption = index;
      item.surface.onCaption(index);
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

async function startEngine() {
  if (engine || loading || failed) return;
  const abort = new AbortController();
  loading = abort;
  try {
    const { createEngine } = await import("./engine");
    const created = await createEngine({
      assets: SCENE_ASSETS,
      lite: matchMedia("(max-width: 743px)").matches,
      signal: abort.signal,
    });
    if (abort.signal.aborted) {
      created.dispose();
      return;
    }
    engine = created;
    loading = null;
    live.forEach((item) => {
      item.surface.onStatus("ready");
      item.dirty = true;
    });
    schedule();
  } catch {
    loading = null;
    if (abort.signal.aborted) return;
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
    resizer?.disconnect();
    watch.disconnect();
    window.removeEventListener("scroll", onScroll);
    window.removeEventListener("resize", onTheme);
    dark.removeEventListener("change", onTheme);
    motion.removeEventListener("change", onTheme);
    cancelAnimationFrame(raf);
    raf = 0;
    observer = null;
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
  const item: Live = {
    surface,
    visible: false,
    current: reduced() ? 1 : 0,
    target: reduced() ? 1 : 0,
    dirty: true,
    caption: -1,
  };
  live.add(item);
  if (!teardown) start();
  observer?.observe(surface.track);
  resizer?.observe(surface.canvas);
  return () => {
    live.delete(item);
    observer?.unobserve(surface.track);
    resizer?.unobserve(surface.canvas);
    if (live.size === 0) {
      teardown?.();
      teardown = null;
      loading?.abort();
      loading = null;
      engine?.dispose();
      engine = null;
      failed = false;
    }
  };
}
