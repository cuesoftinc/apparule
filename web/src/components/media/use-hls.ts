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

/** WebKit's own engine: Safari on macOS and every browser on iOS. */
function isWebKit(): boolean {
  const ua = navigator.userAgent;
  return (
    /iPhone|iPad|iPod/.test(ua) ||
    (/Safari\//.test(ua) && !/Chrome|Chromium|Android|Edg|OPR|Firefox/.test(ua))
  );
}

/**
 * Native HLS only where the engine is WebKit, or where there is no
 * MediaSource for hls.js to use. Chrome answers canPlayType "maybe" yet its
 * native player refuses BYTERANGE TS playlists (MEDIA_ERR_SRC_NOT_SUPPORTED).
 */
function prefersNative(): boolean {
  return playsNatively() && (isWebKit() || !("MediaSource" in window));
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
 * Plays an m3u8 in `ref`: natively on WebKit, through hls.js elsewhere. Segment URLs come signed from the playlist and are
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
    let cancelled = false;
    let destroy: (() => void) | undefined;
    const playNatively = () => {
      video.src = manifest;
      destroy = () => {
        video.removeAttribute("src");
        video.load();
      };
    };
    if (prefersNative()) {
      playNatively();
      return () => destroy?.();
    }
    freshImport(() => import("hls.js"))
      .then(({ default: Hls }) => {
        if (cancelled) return;
        if (!Hls.isSupported()) {
          if (playsNatively()) playNatively();
          else onError?.();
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
