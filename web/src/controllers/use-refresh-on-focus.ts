"use client";

// Reads a list's first page again when the person comes back to the tab or
// the window, at most once per gap (the visibility and focus events arrive
// together on a tab return).
import { useEffect, useRef } from "react";

export const FOCUS_REFRESH_GAP_MS = 15_000;

export function useRefreshOnFocus(
  refresh: () => unknown,
  enabled = true,
  gapMs = FOCUS_REFRESH_GAP_MS,
) {
  const refreshRef = useRef(refresh);
  useEffect(() => {
    refreshRef.current = refresh;
  });

  useEffect(() => {
    if (!enabled) return;
    let last = Date.now();
    const onReturn = () => {
      if (document.visibilityState === "hidden") return;
      const now = Date.now();
      if (now - last < gapMs) return;
      last = now;
      void refreshRef.current();
    };
    document.addEventListener("visibilitychange", onReturn);
    window.addEventListener("focus", onReturn);
    return () => {
      document.removeEventListener("visibilitychange", onReturn);
      window.removeEventListener("focus", onReturn);
    };
  }, [enabled, gapMs]);
}
