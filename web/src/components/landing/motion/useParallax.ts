import { useEffect, type RefObject } from "react";
import { motionMode, watchReducedMotion } from "./env";
import { subscribeScroll } from "./scroll-loop";

export interface ParallaxOptions {
  /** Distance in px the layer travels while its section crosses the viewport. */
  amplitude: number;
  /** "center": no offset when the section is mid-screen. "top": none at the top of the page, growing as it scrolls away. */
  origin?: "center" | "top";
}

// The layer's offset comes from the position of its (untransformed) host
// section, so writing the transform never feeds back into the measurement.
// Only `transform` is written, only while the host is on screen, in a single
// frame per scroll burst, and it follows the scroll exactly (no easing, no
// momentum, nothing that can overshoot or shake). Reduce Motion writes none.
export function useParallax(
  ref: RefObject<HTMLElement | null>,
  { amplitude, origin = "center" }: ParallaxOptions,
) {
  useEffect(() => {
    const el = ref.current;
    if (!el || motionMode() !== "on") return;
    const host =
      el.closest<HTMLElement>("[data-section]") ?? el.parentElement ?? el;

    const write = () => {
      const box = host.getBoundingClientRect();
      const vh = window.innerHeight;
      const progress =
        origin === "top"
          ? -window.scrollY / Math.max(box.height, 1)
          : (box.top + box.height / 2 - vh / 2) / (vh / 2 + box.height / 2);
      const clamped = Math.max(-1, Math.min(1, progress));
      el.style.transform = `translate3d(0, ${(-clamped * amplitude).toFixed(1)}px, 0)`;
    };

    let stopScroll: (() => void) | null = null;
    const start = () => {
      if (!stopScroll) stopScroll = subscribeScroll(write);
    };
    const stop = () => {
      stopScroll?.();
      stopScroll = null;
    };
    let visible = false;
    const observer = new IntersectionObserver(
      (entries) => {
        visible = entries[entries.length - 1]?.isIntersecting ?? false;
        if (motionMode() !== "on") return;
        if (visible) start();
        else {
          stop();
          write();
        }
      },
      { threshold: 0 },
    );
    observer.observe(host);
    const stopWatching = watchReducedMotion(() => {
      if (motionMode() !== "on") {
        stop();
        el.style.removeProperty("transform");
      } else if (visible) start();
    });
    return () => {
      observer.disconnect();
      stopWatching();
      stop();
      el.style.removeProperty("transform");
    };
  }, [ref, amplitude, origin]);
}
