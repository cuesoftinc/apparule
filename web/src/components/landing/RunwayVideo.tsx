"use client";

import clsx from "clsx";
import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type KeyboardEvent,
  type PointerEvent,
} from "react";
import { PauseMark, PlayMark, ReplayMark } from "./landing-glyphs";
import { CONTROL, FOCUS, MOTION, STATE, ty } from "./landing-type";
import { Pill } from "./parts";

/** The clip's length in seconds, shown until the file reports its own. */
export const RUNWAY_CLIP_SECONDS = 10;

const CLIP_DIR = "/landing/runway";
/** Tiles at or under this many device pixels wide take the 480p files. */
const SMALL_TILE_PX = 480;
const KEY_STEP = 1;
const PAGE_STEP = 5;

/** Seconds as the pill's clock: 0:03, 1:07. */
export function formatClock(seconds: number): string {
  const whole =
    Number.isFinite(seconds) && seconds > 0 ? Math.floor(seconds) : 0;
  return `${Math.floor(whole / 60)}:${String(whole % 60).padStart(2, "0")}`;
}

function clipUrl(video: HTMLVideoElement, tileWidth: number): string {
  const small = tileWidth * (window.devicePixelRatio || 1) <= SMALL_TILE_PX;
  if (!small) return `${CLIP_DIR}/runway-720p.mp4`;
  const webm = video.canPlayType('video/webm; codecs="vp9"') !== "";
  return `${CLIP_DIR}/runway-480p.${webm ? "webm" : "mp4"}`;
}

interface RunwayVideoProps {
  /** The still under the clip; shown until the first frame plays. */
  poster: string;
  /** Where the clip is anchored inside the tile, e.g. "50% 12%". */
  position?: string;
}

// Runway Walk: a real, silent clip over the walk picture with its Motion Cue
// as the controls. It starts muted and inline once half the tile is in view
// (never under Reduce Motion, which keeps the still until Play is pressed),
// pauses out of view and resumes, plays once and holds its last frame (the
// cue then offers Replay), and the cue plays, pauses and scrubs it. The still and the
// clip's first frame are different compositions, so the clip replaces the still
// in one step: a fade would show both models at once. Place it inside
// a `relative overflow-hidden` tile that already shows the poster picture.
export function RunwayVideo({
  poster,
  position = "50% 12%",
}: RunwayVideoProps) {
  const videoRef = useRef<HTMLVideoElement>(null);
  const trackRef = useRef<HTMLDivElement>(null);
  const barRef = useRef<HTMLSpanElement>(null);
  const fillRef = useRef<HTMLSpanElement>(null);
  const thumbRef = useRef<HTMLSpanElement>(null);
  const inView = useRef(false);
  const userPaused = useRef(false);
  const ended = useRef(false);
  const reduced = useRef(false);
  const pendingSeek = useRef<number | null>(null);
  const shownSecond = useRef(0);
  const duration = useRef(RUNWAY_CLIP_SECONDS);

  const [playing, setPlaying] = useState(false);
  const [finished, setFinished] = useState(false);
  const [shown, setShown] = useState(false);
  const [scrubbing, setScrubbing] = useState(false);
  const [second, setSecond] = useState(0);
  const [length, setLength] = useState(RUNWAY_CLIP_SECONDS);

  const paint = useCallback((time: number) => {
    const total = duration.current;
    const ratio = total > 0 ? Math.min(Math.max(time / total, 0), 1) : 0;
    if (fillRef.current) fillRef.current.style.width = `${ratio * 100}%`;
    if (thumbRef.current) thumbRef.current.style.left = `${ratio * 100}%`;
    const whole = Math.floor(time);
    if (whole !== shownSecond.current) {
      shownSecond.current = whole;
      setSecond(whole);
    }
  }, []);

  const attach = useCallback((): HTMLVideoElement | null => {
    const video = videoRef.current;
    if (!video) return null;
    if (!video.getAttribute("src")) {
      const width = trackRef.current?.closest("[data-span]")?.clientWidth;
      video.src = clipUrl(video, width ?? video.clientWidth);
      video.load();
    }
    return video;
  }, []);

  const start = useCallback(() => {
    const video = attach();
    if (!video) return;
    video.muted = true;
    video.play().catch(() => {
      // Autoplay refused: the still stays and the cue reads Play.
    });
  }, [attach]);

  const stop = useCallback(() => {
    videoRef.current?.pause();
  }, []);

  // Muted autoplay in view, a pause out of view, Reduce Motion and the tab.
  useEffect(() => {
    const video = videoRef.current;
    const tile = video?.parentElement;
    if (!video || !tile) return;
    video.muted = true;
    const query = window.matchMedia?.("(prefers-reduced-motion: reduce)");
    reduced.current = query?.matches ?? false;

    const sync = () => {
      const want =
        inView.current &&
        !userPaused.current &&
        !ended.current &&
        !reduced.current &&
        document.visibilityState === "visible";
      if (want) start();
      else stop();
    };
    const onMotion = () => {
      reduced.current = query?.matches ?? false;
      if (reduced.current) stop();
    };
    const observer =
      typeof IntersectionObserver === "undefined"
        ? null
        : new IntersectionObserver(
            ([entry]) => {
              inView.current = entry.isIntersecting;
              sync();
            },
            { threshold: 0.5 },
          );
    observer?.observe(tile);
    query?.addEventListener("change", onMotion);
    document.addEventListener("visibilitychange", sync);
    return () => {
      observer?.disconnect();
      query?.removeEventListener("change", onMotion);
      document.removeEventListener("visibilitychange", sync);
    };
  }, [start, stop]);

  // The smooth fill reads the clock every frame while playing.
  useEffect(() => {
    if (!playing || scrubbing) return;
    let frame = 0;
    const tick = () => {
      const video = videoRef.current;
      if (video) paint(video.currentTime);
      frame = requestAnimationFrame(tick);
    };
    frame = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(frame);
  }, [playing, scrubbing, paint]);

  const toggle = () => {
    const video = videoRef.current;
    if (!video) return;
    if (video.paused) {
      userPaused.current = false;
      ended.current = false;
      setFinished(false);
      start();
    } else {
      userPaused.current = true;
      stop();
    }
  };

  const seekTo = (time: number) => {
    const total = duration.current;
    const target = Math.min(Math.max(time, 0), total);
    paint(target);
    const video = attach();
    if (!video) return;
    if (video.readyState >= 1) video.currentTime = target;
    else pendingSeek.current = target;
  };

  const seekFromPointer = (event: PointerEvent<HTMLDivElement>) => {
    const box = barRef.current?.getBoundingClientRect();
    if (!box || box.width === 0) return;
    const ratio = (event.clientX - box.left) / box.width;
    seekTo(ratio * duration.current);
  };

  const onKey = (event: KeyboardEvent<HTMLDivElement>) => {
    const now = videoRef.current?.currentTime ?? 0;
    const steps: Record<string, number> = {
      ArrowRight: now + KEY_STEP,
      ArrowUp: now + KEY_STEP,
      ArrowLeft: now - KEY_STEP,
      ArrowDown: now - KEY_STEP,
      PageUp: now + PAGE_STEP,
      PageDown: now - PAGE_STEP,
      Home: 0,
      End: duration.current,
    };
    const target = steps[event.key];
    if (target === undefined) return;
    event.preventDefault();
    seekTo(target);
  };

  return (
    <>
      <video
        ref={videoRef}
        data-testid="runway-video"
        aria-hidden="true"
        tabIndex={-1}
        muted
        playsInline
        preload="none"
        poster={poster}
        disablePictureInPicture
        disableRemotePlayback
        controlsList="nodownload nofullscreen noremoteplayback"
        data-shown={shown}
        style={{ objectPosition: position }}
        className={clsx(
          "pointer-events-none absolute inset-0 size-full object-cover",
          shown ? "opacity-100" : "opacity-0",
        )}
        onLoadedMetadata={(event) => {
          const video = event.currentTarget;
          if (Number.isFinite(video.duration) && video.duration > 0) {
            duration.current = video.duration;
            setLength(video.duration);
          }
          if (pendingSeek.current !== null) {
            video.currentTime = pendingSeek.current;
            pendingSeek.current = null;
          }
        }}
        onPlaying={() => {
          setPlaying(true);
          setShown(true);
        }}
        onPause={() => setPlaying(false)}
        onEnded={() => {
          ended.current = true;
          setFinished(true);
        }}
        onSeeked={(event) => {
          setShown(true);
          if (!scrubbing) paint(event.currentTarget.currentTime);
        }}
        onTimeUpdate={(event) => {
          if (!scrubbing) paint(event.currentTarget.currentTime);
        }}
      />
      <Pill className="absolute bottom-[47px] left-[11px]">Runway Walk</Pill>
      <div
        role="group"
        aria-label="Runway Walk controls"
        className={clsx(
          "absolute bottom-[11px] left-[11px] flex items-center gap-2 rounded-full bg-ln-ground py-1.5 pr-2.5 pl-1.5",
          ty("label"),
        )}
      >
        <button
          type="button"
          data-testid="runway-play"
          aria-label={
            playing
              ? "Pause Runway Walk"
              : finished
                ? "Replay Runway Walk"
                : "Play Runway Walk"
          }
          onClick={toggle}
          className={clsx(
            "-m-1.5 flex size-7 shrink-0 items-center justify-center rounded-full",
            CONTROL,
            STATE.ghost,
          )}
        >
          {playing ? (
            <PauseMark className="text-ln-text" />
          ) : finished ? (
            <ReplayMark className="text-ln-text" />
          ) : (
            <PlayMark className="text-ln-text" />
          )}
        </button>
        <div
          ref={trackRef}
          data-testid="runway-scrub"
          role="slider"
          tabIndex={0}
          aria-label="Seek Runway Walk"
          aria-orientation="horizontal"
          aria-valuemin={0}
          aria-valuemax={Math.round(length)}
          aria-valuenow={second}
          aria-valuetext={`${formatClock(second)} of ${formatClock(length)}`}
          onKeyDown={onKey}
          onPointerDown={(event) => {
            event.currentTarget.setPointerCapture?.(event.pointerId);
            setScrubbing(true);
            seekFromPointer(event);
          }}
          onPointerMove={(event) => {
            if (scrubbing) seekFromPointer(event);
          }}
          onPointerUp={(event) => {
            event.currentTarget.releasePointerCapture?.(event.pointerId);
            setScrubbing(false);
          }}
          onPointerCancel={() => setScrubbing(false)}
          className={clsx(
            "group relative -my-1.5 -mx-1 flex h-7 w-16 shrink-0 cursor-pointer touch-none items-center rounded-full px-1",
            FOCUS,
          )}
        >
          <span
            ref={barRef}
            className="relative block h-1 w-full rounded-full bg-ln-line"
          >
            <span className="absolute inset-0 overflow-hidden rounded-full">
              <span
                ref={fillRef}
                data-testid="runway-fill"
                className="block h-1 bg-ln-accent"
                style={{ width: "0%" }}
              />
            </span>
            <span
              ref={thumbRef}
              aria-hidden="true"
              className={clsx(
                "pointer-events-none absolute top-1/2 size-2.5 -translate-x-1/2 -translate-y-1/2 rounded-full bg-ln-accent opacity-0 group-hover:opacity-100 group-focus-visible:opacity-100 [@media(pointer:coarse)]:opacity-100",
                scrubbing && "opacity-100",
                MOTION,
              )}
              style={{ left: "0%" }}
            />
          </span>
        </div>
        <span
          data-testid="runway-time"
          className="[font-variant-numeric:tabular-nums]"
        >
          {formatClock(second)} / {formatClock(length)}
        </span>
      </div>
    </>
  );
}
