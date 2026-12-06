"use client";

import { useSyncExternalStore } from "react";

/** Live `matchMedia` result; `fallback` is the server and first-paint value. */
export function useMediaQuery(query: string, fallback = false): boolean {
  return useSyncExternalStore(
    (notify) => {
      const mql = window.matchMedia(query);
      mql.addEventListener("change", notify);
      return () => mql.removeEventListener("change", notify);
    },
    () => window.matchMedia(query).matches,
    () => fallback,
  );
}

export function usePrefersReducedMotion(): boolean {
  return useMediaQuery("(prefers-reduced-motion: reduce)");
}

function canPlayHlsNatively(): boolean {
  return (
    document
      .createElement("video")
      .canPlayType("application/vnd.apple.mpegurl") !== ""
  );
}

/** True where the browser plays HLS itself (Safari); elsewhere the poster stands in. */
export function useNativeHls(): boolean {
  return useSyncExternalStore(
    () => () => {},
    canPlayHlsNatively,
    () => false,
  );
}
