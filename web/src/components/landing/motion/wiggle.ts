import { motionMode } from "./env";
import { watch } from "./reveal-observer";

// A springy shake of one card or phone: rotate and translate on top of
// whatever the element is already doing (hover lift, tilt, float), so it
// never fights them. Hover and tap play it; one visible element at a time
// gets an idle nudge every 8 to 12 seconds to invite a tap.
export const WIGGLE_MS = 460;
export const NUDGE_MIN_MS = 8000;
export const NUDGE_MAX_MS = 12000;

const KEYFRAMES: Keyframe[] = [
  { rotate: "0deg", translate: "0px 0px", offset: 0 },
  { rotate: "-2deg", translate: "-3px -1px", offset: 0.16 },
  { rotate: "1.7deg", translate: "3px -2px", offset: 0.38 },
  { rotate: "-1.1deg", translate: "-2px 0px", offset: 0.6 },
  { rotate: "0.55deg", translate: "1px 0px", offset: 0.8 },
  { rotate: "0deg", translate: "0px 0px", offset: 1 },
];

/** Plays the shake; false when it did not start (reduced motion, already shaking, no WAAPI). */
export function wiggle(el: HTMLElement): boolean {
  if (motionMode() !== "on" || typeof el.animate !== "function") return false;
  if (el.dataset.wiggling) return false;
  if (el.dataset.state === "in") return false;
  el.dataset.wiggling = "true";
  const run = el.animate(KEYFRAMES, {
    duration: WIGGLE_MS,
    easing: "cubic-bezier(0.34, 1.32, 0.64, 1)",
    composite: "add",
  });
  const release = () => delete el.dataset.wiggling;
  run.addEventListener("finish", release);
  run.addEventListener("cancel", release);
  return true;
}

// ---- idle nudge: one element at a time, only while it is on screen ----------
interface Candidate {
  visible: boolean;
}
const candidates = new Map<HTMLElement, Candidate>();
let timer: ReturnType<typeof setTimeout> | undefined;

function nextDelay(): number {
  return NUDGE_MIN_MS + Math.random() * (NUDGE_MAX_MS - NUDGE_MIN_MS);
}

function tick() {
  timer = undefined;
  if (candidates.size === 0) return;
  if (!document.hidden && motionMode() === "on") {
    const pool = [...candidates].filter(([, c]) => c.visible).map(([el]) => el);
    const pick = pool[Math.floor(Math.random() * pool.length)];
    if (pick) wiggle(pick);
  }
  timer = setTimeout(tick, nextDelay());
}

/** Adds an element to the idle nudge; returns the disposer. */
export function registerNudge(el: HTMLElement): () => void {
  const entry: Candidate = { visible: false };
  candidates.set(el, entry);
  const stop = watch(
    el,
    ({ isIntersecting }) => {
      entry.visible = isIntersecting;
    },
    { ranked: false, once: false },
  );
  timer ??= setTimeout(tick, nextDelay());
  return () => {
    stop();
    candidates.delete(el);
    if (candidates.size === 0 && timer) {
      clearTimeout(timer);
      timer = undefined;
    }
  };
}

/** Elements waiting for a nudge (read by the tests). */
export function nudgeCount(): number {
  return candidates.size;
}
