import { useEffect, type RefObject } from "react";
import { canPointerMotion } from "./env";

export const TILT_MAX_DEG = 8;

// Pointer-driven 3D tilt: the element gets `data-tilting` and four custom
// properties (`--ln-rx`, `--ln-ry` in degrees, `--ln-px`, `--ln-py` as -1 to 1,
// `--ln-hx`, `--ln-hy` for the highlight) while a mouse or pen is over it; the stylesheet draws the tilt,
// the lift, the shadow and the highlight, and springs it back on leave.
// Touch never tilts, and neither does Reduce Motion.
export function useTilt(
  ref: RefObject<HTMLElement | null>,
  {
    max = TILT_MAX_DEG,
    enabled = true,
  }: { max?: number; enabled?: boolean } = {},
) {
  useEffect(() => {
    const el = ref.current;
    if (!el || !enabled) return;
    let frame = 0;
    let x = 0;
    let y = 0;

    const apply = () => {
      frame = 0;
      const box = el.getBoundingClientRect();
      if (box.width === 0 || box.height === 0) return;
      const px = Math.min(Math.max((x - box.left) / box.width, 0), 1);
      const py = Math.min(Math.max((y - box.top) / box.height, 0), 1);
      el.style.setProperty(
        "--ln-ry",
        `${((px - 0.5) * 2 * max).toFixed(2)}deg`,
      );
      el.style.setProperty(
        "--ln-rx",
        `${((0.5 - py) * 2 * max).toFixed(2)}deg`,
      );
      el.style.setProperty("--ln-px", ((px - 0.5) * 2).toFixed(3));
      el.style.setProperty("--ln-py", ((py - 0.5) * 2).toFixed(3));
      el.style.setProperty("--ln-hx", `${(px * 100).toFixed(1)}%`);
      el.style.setProperty("--ln-hy", `${(py * 100).toFixed(1)}%`);
    };
    const reset = () => {
      if (frame) cancelAnimationFrame(frame);
      frame = 0;
      delete el.dataset.tilting;
      for (const name of [
        "--ln-rx",
        "--ln-ry",
        "--ln-px",
        "--ln-py",
        "--ln-hx",
        "--ln-hy",
      ])
        el.style.removeProperty(name);
    };
    const onMove = (e: PointerEvent) => {
      if (e.pointerType === "touch" || !canPointerMotion()) return;
      if (el.dataset.state === "in") return;
      el.dataset.tilting = "true";
      x = e.clientX;
      y = e.clientY;
      if (!frame) frame = requestAnimationFrame(apply);
    };

    el.addEventListener("pointermove", onMove, { passive: true });
    el.addEventListener("pointerleave", reset);
    el.addEventListener("pointercancel", reset);
    return () => {
      el.removeEventListener("pointermove", onMove);
      el.removeEventListener("pointerleave", reset);
      el.removeEventListener("pointercancel", reset);
      reset();
    };
  }, [ref, max, enabled]);
}
