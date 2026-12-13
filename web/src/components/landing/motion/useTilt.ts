import { useEffect, type RefObject } from "react";
import { canPointerMotion } from "./env";

export const TILT_MAX_DEG = 5;

/** Stiffness of the follow (critically damped, no overshoot): about 0.45 s to settle. */
const OMEGA = 10;
const PROPS = [
  "--ln-rx",
  "--ln-ry",
  "--ln-px",
  "--ln-py",
  "--ln-hx",
  "--ln-hy",
  "--ln-lift",
] as const;

type Spring = { at: number; speed: number; goal: number };

/** The exact step of a critically damped spring: steady at any frame time, it never swings back and forth. */
function step(s: Spring, dt: number) {
  const offset = s.at - s.goal;
  const k = s.speed + OMEGA * offset;
  const decay = Math.exp(-OMEGA * dt);
  s.at = s.goal + (offset + k * dt) * decay;
  s.speed = (s.speed - OMEGA * k * dt) * decay;
}

function still(s: Spring): boolean {
  return Math.abs(s.goal - s.at) < 0.002 && Math.abs(s.speed) < 0.01;
}

// Pointer-driven 3D tilt that glides: the pointer sets a goal and a critically
// damped spring carries the card there every frame, so the card never jumps to
// an angle and never overshoots; on leave the same spring carries it back to
// flat, and only then is `data-tilting` removed. The element gets
// `--ln-rx`/`--ln-ry` (degrees), `--ln-px`/`--ln-py` (-1 to 1),
// `--ln-hx`/`--ln-hy` (the highlight) and `--ln-lift` (0 to 1, the lift, the
// shadow and the highlight's strength); the stylesheet draws them with no
// transitions of its own. Touch never tilts, and neither does Reduce Motion.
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
    const x: Spring = { at: 0, speed: 0, goal: 0 };
    const y: Spring = { at: 0, speed: 0, goal: 0 };
    const lift: Spring = { at: 0, speed: 0, goal: 0 };
    let frame = 0;
    let last = 0;
    // the card's untilted box, read when the pointer arrives and kept in step with the scroll, so the
    // tilt itself never moves the box the pointer is measured against
    let box: {
      left: number;
      top: number;
      width: number;
      height: number;
    } | null = null;
    let scrolledX = 0;
    let scrolledY = 0;

    const write = () => {
      el.style.setProperty("--ln-ry", `${(x.at * max).toFixed(3)}deg`);
      el.style.setProperty("--ln-rx", `${(-y.at * max).toFixed(3)}deg`);
      el.style.setProperty("--ln-px", x.at.toFixed(4));
      el.style.setProperty("--ln-py", y.at.toFixed(4));
      el.style.setProperty("--ln-hx", `${((x.at + 1) * 50).toFixed(2)}%`);
      el.style.setProperty("--ln-hy", `${((y.at + 1) * 50).toFixed(2)}%`);
      el.style.setProperty("--ln-lift", lift.at.toFixed(4));
    };
    const clear = () => {
      delete el.dataset.tilting;
      for (const name of PROPS) el.style.removeProperty(name);
      x.at = x.speed = x.goal = 0;
      y.at = y.speed = y.goal = 0;
      lift.at = lift.speed = lift.goal = 0;
      box = null;
    };
    const tick = (now: number) => {
      frame = 0;
      const dt = last ? Math.min(1 / 30, (now - last) / 1000) : 1 / 60;
      last = now;
      for (const s of [x, y, lift]) step(s, dt);
      const done = still(x) && still(y) && still(lift);
      if (done && lift.goal === 0) {
        last = 0;
        clear();
        return;
      }
      if (done) {
        x.at = x.goal;
        y.at = y.goal;
        lift.at = lift.goal;
        x.speed = y.speed = lift.speed = 0;
      }
      write();
      if (done) last = 0;
      else frame = requestAnimationFrame(tick);
    };
    const run = () => {
      if (!frame) frame = requestAnimationFrame(tick);
    };
    const onMove = (e: PointerEvent) => {
      if (e.pointerType === "touch" || !canPointerMotion()) return;
      if (el.dataset.state === "in") return;
      if (!box) {
        const r = el.getBoundingClientRect();
        if (r.width === 0 || r.height === 0) return;
        box = { left: r.left, top: r.top, width: r.width, height: r.height };
        scrolledX = window.scrollX;
        scrolledY = window.scrollY;
      }
      const left = box.left - (window.scrollX - scrolledX);
      const top = box.top - (window.scrollY - scrolledY);
      const px = Math.min(Math.max((e.clientX - left) / box.width, 0), 1);
      const py = Math.min(Math.max((e.clientY - top) / box.height, 0), 1);
      el.dataset.tilting = "true";
      x.goal = (px - 0.5) * 2;
      y.goal = (py - 0.5) * 2;
      lift.goal = 1;
      run();
    };
    const onLeave = () => {
      if (!el.dataset.tilting) return;
      x.goal = 0;
      y.goal = 0;
      lift.goal = 0;
      box = null;
      run();
    };

    el.addEventListener("pointermove", onMove, { passive: true });
    el.addEventListener("pointerleave", onLeave);
    el.addEventListener("pointercancel", onLeave);
    return () => {
      el.removeEventListener("pointermove", onMove);
      el.removeEventListener("pointerleave", onLeave);
      el.removeEventListener("pointercancel", onLeave);
      if (frame) cancelAnimationFrame(frame);
      frame = 0;
      clear();
    };
  }, [ref, max, enabled]);
}
