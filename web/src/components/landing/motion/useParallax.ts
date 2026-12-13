import { useEffect, type RefObject } from "react";
import { motionMode } from "./env";
import { watch } from "./reveal-observer";
import { stableViewportHeight } from "./viewport";
import { scrollLag, subscribeScroll } from "./scroll-loop";

export interface ParallaxOptions {
  /** Distance in px the layer travels while its section crosses the viewport. */
  amplitude: number;
  /** "center": no offset when the section is mid-screen. "top": none at the top of the page, growing as it scrolls away. */
  origin?: "center" | "top";
}

// The layer's offset comes from the position of its (untransformed) host
// section, so writing the transform never feeds back into the measurement.
// Only `transform` is written, only while the host is on screen, in a
// single frame per scroll burst; will-change is held only while it moves.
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
      const lag = scrollLag();
      const box = host.getBoundingClientRect();
      const top = box.top + lag;
      const vh = stableViewportHeight();
      const progress =
        origin === "top"
          ? -(window.scrollY - lag) / Math.max(box.height, 1)
          : (top + box.height / 2 - vh / 2) / (vh / 2 + box.height / 2);
      const clamped = Math.max(-1, Math.min(1, progress));
      el.style.transform = `translate3d(0, ${(-clamped * amplitude).toFixed(1)}px, 0)`;
    };

    let stopScroll: (() => void) | null = null;
    const stopWatch = watch(
      host,
      ({ isIntersecting }) => {
        if (isIntersecting && !stopScroll) {
          el.style.willChange = "transform";
          stopScroll = subscribeScroll(write);
        } else if (!isIntersecting && stopScroll) {
          stopScroll();
          stopScroll = null;
          write();
          el.style.removeProperty("will-change");
        }
      },
      { ranked: false, once: false },
    );
    return () => {
      stopWatch();
      stopScroll?.();
      el.style.removeProperty("transform");
      el.style.removeProperty("will-change");
    };
  }, [ref, amplitude, origin]);
}
