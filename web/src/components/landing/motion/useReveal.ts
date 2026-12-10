import { useLayoutEffect, type RefObject } from "react";
import { motionMode } from "./env";
import { watchOnce } from "./reveal-observer";

// A reveal is three states on the element, kept in the DOM (never React
// state, so nothing re-renders and the server HTML is the same markup): no
// `data-state` = waiting (hidden only once the page has set its motion mode
// to "on"), "in" = fading and rising in, "done" = at rest with nothing left
// to animate. It runs once per page view and never exits or replays.
export const FADE_MS = 600;
export const MOVE_MS = 700;
/** The section's main media follows its header by this much. */
export const MEDIA_DELAY_MS = 120;
/** Siblings in a row follow each other by this much, at most MAX_STEPS times. */
export const STEP_MS = 80;
export const MAX_STEPS = 3;

/** The delay of a reveal: the header goes first, media 120 ms later, siblings 80 ms each (at most 3 steps). */
export function revealDelay(media: boolean, step: number): number {
  const steps = Math.min(Math.max(Math.round(step), 0), MAX_STEPS);
  return (media ? MEDIA_DELAY_MS : 0) + steps * STEP_MS;
}

export function useReveal(ref: RefObject<HTMLElement | null>, delayMs: number) {
  useLayoutEffect(() => {
    const el = ref.current;
    if (!el || motionMode() !== "on") return;
    // On screen (or passed) at mount: painted in place, never animated.
    if (el.getBoundingClientRect().top < window.innerHeight) {
      el.dataset.state = "done";
      return () => {
        delete el.dataset.state;
      };
    }
    let settle: ReturnType<typeof setTimeout> | undefined;
    const stop = watchOnce(el, () => {
      el.dataset.state = "in";
      settle = setTimeout(
        () => {
          el.dataset.state = "done";
        },
        Math.max(FADE_MS, MOVE_MS) + delayMs,
      );
    });
    return () => {
      stop();
      clearTimeout(settle);
      delete el.dataset.state;
    };
  }, [ref, delayMs]);
}
