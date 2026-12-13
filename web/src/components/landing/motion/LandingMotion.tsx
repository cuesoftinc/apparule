"use client";

import { useEffect, useLayoutEffect, useRef } from "react";
import { motionMode, watchReducedMotion } from "./env";
import { freezeViewportUnits, stableViewportHeight } from "./viewport";
import { subscribeScroll } from "./scroll-loop";
import "./motion.css";

const useIsoLayoutEffect =
  typeof window === "undefined" ? useEffect : useLayoutEffect;

// A flick faster than this (px per second) is not read: the stories and the
// cards' slide out hold still until the page settles.
export const FAST_SCROLL_PX_PER_S = 1400;
export const FAST_SCROLL_SETTLE_MS = 200;

// Mounted once at the top of the landing page. It sets the page's motion
// mode on the `.landing` wrapper (the stylesheet hides nothing before this
// runs, so the server HTML and no-script visitors see everything), keeps it
// in step with Reduce Motion, and draws the scroll progress hairline.
export function LandingMotion() {
  const bar = useRef<HTMLDivElement | null>(null);

  // one screen height for every pinned stage and track, frozen per width, set before the first paint
  useIsoLayoutEffect(() => {
    const root = bar.current?.closest<HTMLElement>(".landing");
    return root ? freezeViewportUnits(root) : undefined;
  }, []);

  useIsoLayoutEffect(() => {
    const root = bar.current?.closest<HTMLElement>(".landing");
    if (!root) return;
    const apply = () => {
      root.dataset.motion = motionMode();
    };
    apply();
    const stop = watchReducedMotion(apply);
    return () => {
      stop();
      delete root.dataset.motion;
    };
  }, []);

  // `data-scrolling="fast"` while the page is flicked: the stylesheet pauses
  // the phone stories and snaps the cards' slide out, so scrolling stays free.
  useEffect(() => {
    const root = bar.current?.closest<HTMLElement>(".landing");
    if (!root || motionMode() !== "on") return;
    let lastY = window.scrollY;
    let lastT = performance.now();
    let settle: ReturnType<typeof setTimeout> | undefined;
    const onScroll = () => {
      const now = performance.now();
      const y = window.scrollY;
      const speed = (Math.abs(y - lastY) / Math.max(now - lastT, 1)) * 1000;
      lastY = y;
      lastT = now;
      if (speed < FAST_SCROLL_PX_PER_S) return;
      root.dataset.scrolling = "fast";
      clearTimeout(settle);
      settle = setTimeout(() => {
        delete root.dataset.scrolling;
      }, FAST_SCROLL_SETTLE_MS);
    };
    window.addEventListener("scroll", onScroll, { passive: true });
    return () => {
      window.removeEventListener("scroll", onScroll);
      clearTimeout(settle);
      delete root.dataset.scrolling;
    };
  }, []);

  // Browsers with scroll-driven animations run the hairline on the
  // compositor from the stylesheet; the others get it from the shared loop.
  useEffect(() => {
    const el = bar.current;
    if (
      !el ||
      motionMode() !== "on" ||
      (typeof CSS !== "undefined" &&
        CSS.supports?.("animation-timeline: scroll()"))
    )
      return;
    const write = () => {
      const max =
        document.documentElement.scrollHeight - stableViewportHeight();
      const p = max > 0 ? Math.min(window.scrollY / max, 1) : 0;
      el.style.transform = `scaleX(${p.toFixed(4)})`;
    };
    return subscribeScroll(write);
  }, []);

  return (
    <div
      ref={bar}
      aria-hidden="true"
      data-progress=""
      className="ln-progress"
    />
  );
}
