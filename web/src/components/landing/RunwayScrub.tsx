"use client";

import { useEffect, useRef, type RefObject } from "react";
import clsx from "clsx";
import {
  RUNWAY_SCENE_CLIP,
  SCRUB_SMALL_PX,
  scrubSrc,
  type RunwayClip,
} from "./runway-clips";
import { damp, sceneProgress } from "./scenes/sceneManager";

/** The video's time moves this far (in frames' worth of seconds) before a new seek is asked for. */
const SEEK_EPSILON = 1 / 60;
/** Time constant of the follow, in seconds: the picture trails the scroll a little, never jumps. */
const FOLLOW_S = 0.12;

/**
 * Scrolls the runway clip: the scene track's progress is the video's current
 * time, so scrolling down walks her forward and up walks her back. Every frame
 * of the scrub files is a keyframe, so a seek decodes one picture. The file
 * is fetched whole and played from memory, with the first seek after its
 * first frame loads; seeks run in one requestAnimationFrame loop, one at a time (a new
 * target waits for the last seek to land), only while the track is within a
 * viewport of the screen. `onFrame` fires when the video holds a frame to show;
 * `onFail` when the file cannot be played.
 */
export function RunwayScrub({
  clip = RUNWAY_SCENE_CLIP,
  track,
  stage,
  className,
  onFrame,
  onFail,
}: {
  /** The walk to scrub; the Runway Walk scene's by default. */
  clip?: RunwayClip;
  track: RefObject<HTMLElement | null>;
  stage: RefObject<HTMLElement | null>;
  className?: string;
  onFrame(): void;
  onFail(): void;
}) {
  const video = useRef<HTMLVideoElement>(null);
  const done = useRef({ onFrame, onFail });
  done.current = { onFrame, onFail };

  useEffect(() => {
    const el = video.current;
    const trackEl = track.current;
    const stageEl = stage.current;
    if (!el || !trackEl || !stageEl) return;
    const small =
      el.clientWidth * (window.devicePixelRatio || 1) <= SCRUB_SMALL_PX;
    const webm = el.canPlayType('video/webm; codecs="vp9"') !== "";
    const abort = new AbortController();
    let objectUrl = "";
    let started = false;
    let raf = 0;
    let visible = false;
    let ready = false;
    let shown = false;
    let last = 0;
    let current = -1;
    let velocity = 0;
    // the file is asked for once the scene is within a viewport and a half of the screen
    const start = () => {
      if (started) return;
      started = true;
      // the whole file is fetched first and played from memory, so a seek never waits on the network
      fetch(scrubSrc(clip, small, webm), { signal: abort.signal })
        .then((response) => {
          if (!response.ok) throw new Error(String(response.status));
          return response.blob();
        })
        .then((blob) => {
          objectUrl = URL.createObjectURL(blob);
          el.src = objectUrl;
          el.load();
        })
        .catch(() => {
          if (!abort.signal.aborted) done.current.onFail();
        });
    };
    const duration = () =>
      Number.isFinite(el.duration) && el.duration > 0
        ? el.duration
        : clip.seconds;

    const tick = (now: number) => {
      raf = 0;
      if (!ready || !visible) return;
      const dt = Math.min(0.1, (now - last) / 1000 || 0.016);
      last = now;
      // stay clear of the very last frame, where a seek can land on the end
      const target = targetNow();
      if (current < 0) current = target;
      const next = damp(current, velocity, target, dt, FOLLOW_S);
      current = next.current;
      velocity = next.velocity;
      const settled =
        Math.abs(target - current) < SEEK_EPSILON / 2 &&
        Math.abs(velocity) < 0.02;
      if (settled) {
        current = target;
        velocity = 0;
      }
      if (!el.seeking && Math.abs(el.currentTime - current) > SEEK_EPSILON)
        el.currentTime = current;
      if (!settled || Math.abs(el.currentTime - current) > SEEK_EPSILON)
        schedule();
    };
    const schedule = () => {
      if (!raf) raf = requestAnimationFrame(tick);
    };

    const targetNow = () =>
      sceneProgress(trackEl, stageEl) * Math.max(0, duration() - 0.001);
    const onReady = () => {
      if (ready) return;
      ready = true;
      current = -1;
      // a frame is held once the data loads: at the scroll position's time it is shown now,
      // else the first seek lands it (a seek to the time it is already at never fires "seeked")
      if (!shown && Math.abs(el.currentTime - targetNow()) <= SEEK_EPSILON) {
        shown = true;
        done.current.onFrame();
      }
      schedule();
    };
    const onSeeked = () => {
      if (!shown) {
        shown = true;
        done.current.onFrame();
      }
      schedule();
    };
    const onError = () => done.current.onFail();

    el.addEventListener("loadeddata", onReady);
    el.addEventListener("seeked", onSeeked);
    el.addEventListener("error", onError);
    const seen = new IntersectionObserver(
      ([entry]) => {
        visible = entry.isIntersecting;
        if (visible) {
          start();
          last = performance.now();
          schedule();
        }
      },
      { rootMargin: "150% 0px 150% 0px" },
    );
    seen.observe(trackEl);
    const onScroll = () => schedule();
    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("resize", onScroll);
    return () => {
      cancelAnimationFrame(raf);
      seen.disconnect();
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("resize", onScroll);
      el.removeEventListener("loadeddata", onReady);
      el.removeEventListener("seeked", onSeeked);
      el.removeEventListener("error", onError);
      abort.abort();
      el.removeAttribute("src");
      el.load();
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [clip, track, stage]);

  return (
    <video
      ref={video}
      muted
      playsInline
      preload="auto"
      disablePictureInPicture
      aria-hidden="true"
      tabIndex={-1}
      data-scene-video=""
      className={clsx("no-native-controls", className)}
    />
  );
}
