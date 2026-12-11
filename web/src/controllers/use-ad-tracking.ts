"use client";

// A sponsored card reports one impression once it has been at least half
// visible for a second (D77); a tap on it reports a click. The engine counts a
// serve id once, so a card that scrolls away and back reports at most once.
import { useCallback, useEffect, useRef } from "react";
import { adsRepo } from "@/models/repositories/ads-repo";

export const AD_DWELL_MS = 1000;

const sent = new Set<string>();

/** One click for a serve; failures are dropped (tracking never blocks a tap). */
export function reportAdClick(serveId: string | undefined): void {
  if (!serveId) return;
  void adsRepo.event(serveId, true).catch(() => undefined);
}

/** One impression for a serve, once (a viewer that dwelled on a sponsored story); failures are dropped. */
export function reportAdImpression(serveId: string | undefined): void {
  if (!serveId || sent.has(serveId)) return;
  sent.add(serveId);
  void adsRepo.event(serveId, false).catch(() => sent.delete(serveId));
}

/** A ref callback for the card: impression after half visible for a second. */
export function useAdImpression(serveId: string | undefined) {
  const node = useRef<Element | null>(null);
  const observer = useRef<IntersectionObserver | null>(null);
  const timer = useRef<ReturnType<typeof setTimeout> | null>(null);

  const stop = useCallback(() => {
    if (timer.current) clearTimeout(timer.current);
    timer.current = null;
    observer.current?.disconnect();
    observer.current = null;
  }, []);

  const attach = useCallback(() => {
    stop();
    const el = node.current;
    if (!serveId || !el || sent.has(serveId)) return;
    if (typeof IntersectionObserver === "undefined") return;
    observer.current = new IntersectionObserver(
      (entries) => {
        const visible = entries.some((e) => e.intersectionRatio >= 0.5);
        if (timer.current) clearTimeout(timer.current);
        timer.current = null;
        if (!visible) return;
        timer.current = setTimeout(() => {
          if (sent.has(serveId)) return;
          sent.add(serveId);
          void adsRepo.event(serveId, false).catch(() => sent.delete(serveId));
          stop();
        }, AD_DWELL_MS);
      },
      { threshold: [0, 0.5, 1] },
    );
    observer.current.observe(el);
  }, [serveId, stop]);

  useEffect(() => stop, [stop]);

  return useCallback(
    (el: Element | null) => {
      node.current = el;
      if (el) attach();
      else stop();
    },
    [attach, stop],
  );
}
