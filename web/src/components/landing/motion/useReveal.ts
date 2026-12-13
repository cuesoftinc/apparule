import { useLayoutEffect, type RefObject } from "react";
import { motionMode } from "./env";
import { watch } from "./reveal-observer";
import { pinned } from "./useScrub";

// A reveal is three states on the element, kept in the DOM (never React
// state, so nothing re-renders and the server HTML is the same markup):
// no `data-state` = waiting (hidden once the page has set its motion mode),
// "in" = transitioning, "done" = finished and every animated property and
// will-change released.
export const STAGGER_MS = 70;
export const MAX_RANK = 6;
const SETTLE_MS = 1500;
const SETTLE_REDUCED_MS = 400;

export interface RevealOptions {
  /** "view" runs when the element scrolls in; "load" is pure CSS, nothing to do here. */
  on?: "view" | "load";
  /** Fixed stagger slot; otherwise the order among elements arriving together. */
  index?: number;
  /** Counts toward the stagger rank. */
  ranked?: boolean;
  /** The scroll drives it (useScrub) while motion is on; Reduce Motion still fades it in. */
  scrubbed?: boolean;
}

export function useReveal(
  ref: RefObject<HTMLElement | null>,
  { on = "view", index, ranked = true, scrubbed = false }: RevealOptions = {},
) {
  useLayoutEffect(() => {
    const el = ref.current;
    const mode = motionMode();
    // the scroll drives a scrubbed reveal, except inside a pinned stage, where
    // useScrub cannot read the scroll: there it plays on arrival like any other
    if (
      !el ||
      on === "load" ||
      mode === "off" ||
      (scrubbed && mode === "on" && !pinned(el))
    )
      return;
    // Already on screen (or passed) at mount: it was painted from the server
    // HTML, so it stays as painted and never flashes hidden.
    if (el.getBoundingClientRect().top < window.innerHeight) {
      el.dataset.state = "done";
      return () => {
        delete el.dataset.state;
      };
    }
    let settle: ReturnType<typeof setTimeout> | undefined;
    const stop = watch(
      el,
      ({ rank }) => {
        const slot = index ?? Math.min(rank, MAX_RANK);
        el.style.setProperty("--ln-i", String(slot));
        el.dataset.state = "in";
        const wait =
          motionMode() === "reduced"
            ? SETTLE_REDUCED_MS
            : SETTLE_MS + slot * STAGGER_MS;
        settle = setTimeout(() => {
          el.dataset.state = "done";
        }, wait);
      },
      { ranked, once: true },
    );
    return () => {
      stop();
      clearTimeout(settle);
      delete el.dataset.state;
      el.style.removeProperty("--ln-i");
    };
  }, [ref, on, index, ranked, scrubbed]);
}
