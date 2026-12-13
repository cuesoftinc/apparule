"use client";

import { useEffect, useSyncExternalStore, type RefObject } from "react";
import { freshImport } from "@/lib/fresh-import";

function playsNatively(): boolean {
  return (
    document
      .createElement("video")
      .canPlayType("application/vnd.apple.mpegurl") !== ""
  );
}

function hasMediaSource(): boolean {
  return "ManagedMediaSource" in window || "MediaSource" in window;
}

/** True where the browser plays HLS itself (Safari) or can through hls.js; elsewhere the poster stands in. */
export function useHlsSupported(): boolean {
  return useSyncExternalStore(
    () => () => {},
    () => playsNatively() || hasMediaSource(),
    () => false,
  );
}

const MEDIA_RECOVERIES = 2;

/**
 * Plays an m3u8 in `ref`: natively where the browser says it can, through
 * hls.js elsewhere. Segment URLs come signed from the playlist and are
 * requested exactly as written. Tears the player down on unmount; `onError`
 * hears a failure that cannot be recovered.
 */
export function useHlsSource(
  ref: RefObject<HTMLVideoElement | null>,
  manifest: string | undefined,
  onError?: () => void,
): void {
  useEffect(() => {
    const video = ref.current;
    if (!video || !manifest) return;
    if (playsNatively()) {
      video.src = manifest;
      return () => {
        video.removeAttribute("src");
        video.load();
      };
    }
    let cancelled = false;
    let destroy: (() => void) | undefined;
    freshImport(() => import("hls.js"))
      .then(({ default: Hls }) => {
        if (cancelled) return;
        if (!Hls.isSupported()) {
          onError?.();
          return;
        }
        const hls = new Hls();
        destroy = () => hls.destroy();
        let recoveries = 0;
        hls.on(Hls.Events.ERROR, (_event, data) => {
          if (!data.fatal) return;
          if (
            data.type === Hls.ErrorTypes.MEDIA_ERROR &&
            recoveries < MEDIA_RECOVERIES
          ) {
            recoveries += 1;
            hls.recoverMediaError();
            return;
          }
          onError?.();
        });
        hls.loadSource(manifest);
        hls.attachMedia(video);
      })
      .catch(() => {
        if (!cancelled) onError?.();
      });
    return () => {
      cancelled = true;
      destroy?.();
    };
    // `onError` is read at failure time; a new closure must not reload the stream.
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [ref, manifest]);
}
