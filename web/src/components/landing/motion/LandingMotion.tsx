"use client";

import { useEffect, useLayoutEffect, useRef } from "react";
import { motionMode, watchReducedMotion } from "./env";
import { subscribeScroll } from "./scroll-loop";
import "./motion.css";

const useIsoLayoutEffect =
  typeof window === "undefined" ? useEffect : useLayoutEffect;

// Mounted once at the top of the landing page. It sets the page's motion
// mode on the `.landing` wrapper (the stylesheet hides nothing before this
// runs, so the server HTML and no-script visitors see everything), keeps it
// in step with Reduce Motion, and draws the scroll progress hairline.
export function LandingMotion() {
  const bar = useRef<HTMLDivElement | null>(null);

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
      const max = document.documentElement.scrollHeight - window.innerHeight;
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
