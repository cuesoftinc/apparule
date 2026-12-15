"use client";

import { useEffect, useRef, useState, type RefObject } from "react";
import { whenSettled } from "./settled";

/** How far outside the screen a picture starts loading, in px. */
const NEAR_MARGIN_PX = 200;

/**
 * True once the element is near the screen, or the page has settled: below-the-fold pictures wait for one of the
 * two, so the first screen's paint is not queued behind them (they were fetched at parse, ahead of the largest
 * contentful paint, which a mobile Lighthouse run counts against it). Server render and first render say false.
 */
export function useNear<T extends Element>(): [RefObject<T | null>, boolean] {
  const ref = useRef<T>(null);
  const [near, setNear] = useState(false);
  useEffect(() => {
    const el = ref.current;
    if (!el) return;
    const arm = () => setNear(true);
    const cancelSettled = whenSettled(arm);
    const seen =
      typeof IntersectionObserver === "function"
        ? new IntersectionObserver(
            ([entry]) => {
              if (entry.isIntersecting) arm();
            },
            { rootMargin: `${NEAR_MARGIN_PX}px 0px ${NEAR_MARGIN_PX}px 0px` },
          )
        : null;
    if (seen) seen.observe(el);
    else queueMicrotask(arm);
    return () => {
      seen?.disconnect();
      cancelSettled();
    };
  }, []);
  return [ref, near];
}
