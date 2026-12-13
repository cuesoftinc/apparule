"use client";

// The one post-block step on the web (Apple 1.2): every block and unblock
// announces itself here once the API answers, and every screen that lists
// other people's content reloads, so the blocked person's looks, stories,
// Reels and comments leave at once and come back after Unblock.
import { useEffect, useRef } from "react";

const bus = new EventTarget();

export interface BlockChange {
  username: string;
  blocked: boolean;
}

export function announceBlockChange(change: BlockChange): void {
  bus.dispatchEvent(new CustomEvent("block-change", { detail: change }));
}

export function onBlockChange(
  listener: (change: BlockChange) => void,
): () => void {
  const handler = (event: Event) =>
    listener((event as CustomEvent<BlockChange>).detail);
  bus.addEventListener("block-change", handler);
  return () => bus.removeEventListener("block-change", handler);
}

/**
 * Runs [listener] on every block and unblock while the calling screen is
 * mounted: a list re-reads, and the server no longer serves the blocked pair.
 */
export function useOnBlockChange(listener: (change: BlockChange) => void) {
  const ref = useRef(listener);
  useEffect(() => {
    ref.current = listener;
  });
  useEffect(() => onBlockChange((change) => ref.current(change)), []);
}
