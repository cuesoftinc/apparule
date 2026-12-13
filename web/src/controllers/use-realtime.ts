"use client";

// Socket frames for a screen, and whether the socket is up: a screen polls
// while it is not (api.md §2.5), and rereads on a frame while it is.
import { useEffect, useRef, useSyncExternalStore } from "react";
import { realtime, type RealtimeFrame } from "@/lib/realtime";

/** True while the socket is open. */
export function useRealtimeConnected(): boolean {
  return useSyncExternalStore(
    (onChange) => realtime.onStatus(onChange),
    () => realtime.connected(),
    () => false,
  );
}

/** Calls `handler` for every frame while the component is mounted. */
export function useRealtimeFrames(handler: (frame: RealtimeFrame) => void) {
  const latest = useRef(handler);
  useEffect(() => {
    latest.current = handler;
  });
  useEffect(() => realtime.subscribe((f) => latest.current(f)), []);
}

/** Joins a live room while mounted; its frames arrive through `useRealtimeFrames`. */
export function useLiveRoom(liveId: string | null) {
  useEffect(() => {
    if (!liveId) return;
    return realtime.joinRoom(liveId);
  }, [liveId]);
}

/** A slow reread still runs while the socket is up, in case a ping was lost. */
export const SAFETY_POLL_MS = 60_000;

/** The interval a screen polls at: its own while the socket is down, the slow one while up. */
export const pollEvery = (connected: boolean, ownMs: number): number =>
  connected ? Math.max(ownMs, SAFETY_POLL_MS) : ownMs;
