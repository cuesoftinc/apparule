"use client";

// useHideOnScroll — web twin of mobile BarScrollController. Scrolling down
// over --ap-scroll-hide-distance hides a bar, scrolling up over the shorter
// --ap-scroll-reveal-distance brings it back, and the top of the page always
// shows it. The distances are read from the CSS variables; the slide itself
// is the [data-hide-on-scroll] rule in globals.css. Off under reduced motion.
import { useEffect, useState, type RefObject } from "react";

export interface UseHideOnScrollOptions {
  /** Which edge the bar sits on; it slides off that edge. */
  edge?: "top" | "bottom";
  /** The scroller; the window when not given. */
  scrollRef?: RefObject<HTMLElement | null>;
  /** Keep the bar shown (a menu is open, say). */
  disabled?: boolean;
  /** Hide only under this viewport width in px (a phone bar that is a plain header on wide screens). */
  below?: number;
}

export interface UseHideOnScroll {
  hidden: boolean;
  /** Spread on the bar's root element. */
  barProps: { "data-hide-on-scroll": "top" | "bottom"; "data-hidden"?: "" };
}

function distance(name: string): number {
  const raw = getComputedStyle(document.documentElement)
    .getPropertyValue(name)
    .trim();
  const value = Number.parseFloat(raw);
  // A missing token means the bar never hides rather than a guessed number.
  return Number.isFinite(value) ? value : Number.POSITIVE_INFINITY;
}

export function useHideOnScroll({
  edge = "top",
  scrollRef,
  disabled = false,
  below,
}: UseHideOnScrollOptions = {}): UseHideOnScroll {
  const [hidden, setHidden] = useState(false);

  useEffect(() => {
    const reduce = window.matchMedia?.("(prefers-reduced-motion: reduce)");
    if (disabled || reduce?.matches) return;
    const scroller = scrollRef?.current ?? null;
    const target: HTMLElement | Window = scroller ?? window;
    const read = () => (scroller ? scroller.scrollTop : window.scrollY);
    let last = read();
    let run = 0;

    const onScroll = () => {
      if (below !== undefined && window.innerWidth >= below) {
        run = 0;
        setHidden(false);
        return;
      }
      const y = read();
      const delta = y - last;
      last = y;
      if (y <= 0) {
        run = 0;
        setHidden(false);
        return;
      }
      if (delta === 0) return;
      if (delta > 0 !== run > 0) run = 0;
      run += delta;
      if (run >= distance("--ap-scroll-hide-distance")) setHidden(true);
      else if (-run >= distance("--ap-scroll-reveal-distance"))
        setHidden(false);
    };

    target.addEventListener("scroll", onScroll, { passive: true });
    return () => {
      target.removeEventListener("scroll", onScroll);
      setHidden(false);
    };
  }, [disabled, scrollRef, below]);

  return {
    hidden: hidden && !disabled,
    barProps: {
      "data-hide-on-scroll": edge,
      ...(hidden && !disabled ? { "data-hidden": "" as const } : {}),
    },
  };
}
