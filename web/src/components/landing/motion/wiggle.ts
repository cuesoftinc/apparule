import { motionMode } from "./env";

// A gentle springy shake of one card or phone: rotate and translate on top
// of whatever the element is already doing (hover lift, tilt, float), so it
// never fights them. Only hover and tap play it; nothing shakes on its own.
export const WIGGLE_MS = 380;
// Largest swing of the shake (owner: half the earlier 2 degrees and 3 px).
export const WIGGLE_MAX_DEG = 1;
export const WIGGLE_MAX_PX = 1.5;

const KEYFRAMES: Keyframe[] = [
  { rotate: "0deg", translate: "0px 0px", offset: 0 },
  { rotate: "-1deg", translate: "-1.5px -0.5px", offset: 0.16 },
  { rotate: "0.85deg", translate: "1.5px -1px", offset: 0.38 },
  { rotate: "-0.55deg", translate: "-1px 0px", offset: 0.6 },
  { rotate: "0.3deg", translate: "0.5px 0px", offset: 0.8 },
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
