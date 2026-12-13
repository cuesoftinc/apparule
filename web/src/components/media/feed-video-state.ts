"use client";

import { useSyncExternalStore } from "react";

/** A feed video plays once this share of it is on screen. */
export const PLAY_FROM = 0.5;

type Listener = () => void;
const listeners = new Set<Listener>();
function emit(): void {
  for (const l of listeners) l();
}
function subscribe(l: Listener): () => void {
  listeners.add(l);
  return () => listeners.delete(l);
}

// The session's sound choice: null until a Sound Toggle is tapped, then true
// (muted) or false (sound on) for every feed video.
let muted: boolean | null = null;

export function useFeedMuted(): [boolean, (next: boolean) => void] {
  const value = useSyncExternalStore(
    subscribe,
    () => muted,
    () => null,
  );
  return [
    value ?? true,
    (next) => {
      muted = next;
      emit();
    },
  ];
}

// How much of each feed video shows; the most visible one at or above
// PLAY_FROM is the only one that plays.
const ratios = new Map<string, number>();
let winner: string | null = null;

function elect(): void {
  let best: string | null = null;
  let bestRatio = PLAY_FROM;
  for (const [id, ratio] of ratios) {
    if (ratio >= bestRatio) {
      best = id;
      bestRatio = ratio;
    }
  }
  if (best === winner) return;
  winner = best;
  emit();
}

export function reportVisibleRatio(id: string, ratio: number): void {
  if (ratios.get(id) === ratio) return;
  ratios.set(id, ratio);
  elect();
}

export function forgetVisibleRatio(id: string): void {
  if (ratios.delete(id)) elect();
}

export function useIsWinner(id: string): boolean {
  return useSyncExternalStore(
    subscribe,
    () => winner === id,
    () => false,
  );
}

/** True while the browser asks pages to save data (Chrome's Data Saver, `prefers-reduced-data`). */
export function useReducedData(): boolean {
  return useSyncExternalStore(
    (notify) => {
      const mql = window.matchMedia("(prefers-reduced-data: reduce)");
      mql.addEventListener("change", notify);
      const conn = (
        navigator as Navigator & { connection?: EventTarget | undefined }
      ).connection;
      conn?.addEventListener("change", notify);
      return () => {
        mql.removeEventListener("change", notify);
        conn?.removeEventListener("change", notify);
      };
    },
    () =>
      window.matchMedia("(prefers-reduced-data: reduce)").matches ||
      Boolean(
        (navigator as Navigator & { connection?: { saveData?: boolean } })
          .connection?.saveData,
      ),
    () => false,
  );
}

/** Test seam: forget every ratio and the sound choice. */
export function resetFeedVideoState(): void {
  ratios.clear();
  winner = null;
  muted = null;
  emit();
}
