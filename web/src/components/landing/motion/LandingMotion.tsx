"use client";

import { useEffect, useLayoutEffect } from "react";
import { motionMode, watchReducedMotion } from "./env";
import "./motion.css";

const useIsoLayoutEffect =
  typeof window === "undefined" ? useEffect : useLayoutEffect;

// Mounted once on the landing page. It sets the page's motion mode on the
// `.landing` wrapper (the stylesheet hides nothing before this runs, so the
// server HTML and no-script visitors see everything) and keeps it in step
// with Reduce Motion. It draws nothing.
export function LandingMotion() {
  useIsoLayoutEffect(() => {
    const roots = [...document.querySelectorAll<HTMLElement>(".landing")];
    if (roots.length === 0) return;
    const apply = () => {
      for (const root of roots) root.dataset.motion = motionMode();
    };
    apply();
    const stop = watchReducedMotion(apply);
    return () => {
      stop();
      for (const root of roots) delete root.dataset.motion;
    };
  }, []);
  return null;
}
