import { useEffect, type RefObject } from "react";
import { motionMode } from "./env";
import { watch } from "./reveal-observer";

// A live phone plays its story only while it is on screen in a visible tab:
// `data-live` is "on" then and "off" otherwise (the stylesheet pauses every
// animation inside). It is laid out paused as soon as the page is up, so
// nothing is built while the visitor scrolls. No attribute means the story
// is not running (no script, Reduce Motion), and the plain picture shows.
export function useLiveLoop(ref: RefObject<HTMLElement | null>) {
  useEffect(() => {
    const el = ref.current;
    if (!el || motionMode() !== "on") return;
    let onScreen = false;
    el.dataset.live = "off";
    const apply = () => {
      el.dataset.live = onScreen && !document.hidden ? "on" : "off";
    };
    const stop = watch(
      el,
      ({ isIntersecting }) => {
        onScreen = isIntersecting;
        apply();
      },
      { ranked: false, once: false },
    );
    document.addEventListener("visibilitychange", apply);
    return () => {
      stop();
      document.removeEventListener("visibilitychange", apply);
      delete el.dataset.live;
    };
  }, [ref]);
}
