"use client";

import { N_, tNow } from "@/i18n/marker";
import { FloatingBar } from "@/components/ui/FloatingBar";
import { Pressable } from "@/components/ui/Pressable";
import clsx from "clsx";
import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type KeyboardEvent,
  type PointerEvent,
} from "react";
import { PauseMark, PlayMark } from "./landing-glyphs";
import { CONTROL, FOCUS, MOTION, ty } from "./landing-type";
import { LandingPill } from "./parts";
import { landingAsset } from "@/lib/public-asset";
import { whenSettled } from "./settled";

/** The clip's length in seconds, shown until the file reports its own. */
export const RUNWAY_CLIP_SECONDS = 10;

const CLIP_DIR = "/landing/runway";
/** A film at or under this many device pixels wide takes the 480p files, one at or under the next the 720p file, a wider one the 1080p file. */
const SMALL_FILM_PX = 480;
const MEDIUM_FILM_PX = 720;
const KEY_STEP = 1;
const PAGE_STEP = 5;

/** Seconds as the pill's clock: 0:03, 1:07. */
export function formatClock(seconds: number): string {
  const whole =
    Number.isFinite(seconds) && seconds > 0 ? Math.floor(seconds) : 0;
  return `${Math.floor(whole / 60)}:${String(whole % 60).padStart(2, "0")}`;
}

function clipUrl(video: HTMLVideoElement): string {
  const px = video.clientWidth * (window.devicePixelRatio || 1);
  if (px > MEDIUM_FILM_PX) return landingAsset(`${CLIP_DIR}/runway-1080p.mp4`);
  if (px > SMALL_FILM_PX) return landingAsset(`${CLIP_DIR}/runway-720p.mp4`);
  const webm = video.canPlayType('video/webm; codecs="vp9"') !== "";
  return landingAsset(`${CLIP_DIR}/runway-480p.${webm ? "webm" : "mp4"}`);
}

interface RunwayVideoProps {
  /** The clip's own first frame, shown until it plays, so the swap to video never cuts. */
  poster: string;
  /** The film's description, its accessible name. */
  alt: string;
}

// Runway Walk: the real, silent clip with its Motion Cue as the controls. Its
// poster is the clip's own first frame, so the film shows the same picture
// before and after it starts and nothing cuts or fades. It starts muted and
// inline once half the film is in view (never under Reduce Motion, which
// keeps the poster until Play is pressed), loops while in view, pauses out of
// view and resumes. The cue plays, pauses and scrubs it (WCAG 2.2.2): it shows
// on hover and focus of the film in every state, and for 3 s after a tap on a
// screen that cannot hover. Place it inside a
// `group/film relative overflow-hidden` 9:16 film.
export function RunwayVideo({ poster, alt }: RunwayVideoProps) {
  const videoRef = useRef<HTMLVideoElement>(null);
  const barRef = useRef<HTMLSpanElement>(null);
  const fillRef = useRef<HTMLSpanElement>(null);
  const thumbRef = useRef<HTMLSpanElement>(null);
  const inView = useRef(false);
  const userPaused = useRef(false);
  const reduced = useRef(false);
  const settled = useRef(false);
  const pendingSeek = useRef<number | null>(null);
  const shownSecond = useRef(0);
  const duration = useRef(RUNWAY_CLIP_SECONDS);

  const [playing, setPlaying] = useState(false);
  const [tapped, setTapped] = useState(false);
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
      video.src = clipUrl(video);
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
    const film = video?.parentElement;
    if (!video || !film) return;
    video.muted = true;
    const query = window.matchMedia?.("(prefers-reduced-motion: reduce)");
    reduced.current = query?.matches ?? false;

    const sync = () => {
      const want =
        settled.current &&
        inView.current &&
        !userPaused.current &&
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
    observer?.observe(film);
    // the film's file (a megabyte and more) is fetched once the first screen has settled, not at hydration
    const cancelSettled = whenSettled(() => {
      settled.current = true;
      if (inView.current) sync();
    });
    // a tap on a screen that cannot hover shows the cue for 3 s
    let tapTimer: ReturnType<typeof setTimeout> | undefined;
    const onTap = (event: globalThis.PointerEvent) => {
      if (event.pointerType === "mouse") return;
      setTapped(true);
      clearTimeout(tapTimer);
      tapTimer = setTimeout(() => setTapped(false), 3000);
    };
    film.addEventListener("pointerup", onTap);
    query?.addEventListener("change", onMotion);
    document.addEventListener("visibilitychange", sync);
    return () => {
      cancelSettled();
      observer?.disconnect();
      film.removeEventListener("pointerup", onTap);
      clearTimeout(tapTimer);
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
        aria-label={alt}
        tabIndex={-1}
        muted
        loop
        playsInline
        preload="none"
        poster={poster}
        disablePictureInPicture
        disableRemotePlayback
        controlsList="nodownload nofullscreen noremoteplayback"
        className="no-native-controls pointer-events-none absolute inset-0 size-full object-cover"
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
        onPlaying={() => setPlaying(true)}
        onPause={() => setPlaying(false)}
        onSeeked={(event) => {
          if (!scrubbing) paint(event.currentTarget.currentTime);
        }}
        onTimeUpdate={(event) => {
          if (!scrubbing) paint(event.currentTarget.currentTime);
        }}
      />
      <LandingPill tone="neutral" className="absolute bottom-[52px] start-4">
        {N_("Runway Walk")}
      </LandingPill>
      <FloatingBar
        role="group"
        shadow={false}
        aria-label={N_("Runway Walk controls")}
        data-tapped={tapped ? "" : undefined}
        className={clsx(
          // a player control over the film: neutral dark glass and white marks, never the brand colour, and the same compact size on touch
          "absolute bottom-4 start-4 flex items-center gap-2 border-white/15 bg-black/55 py-1.5 pe-2.5 ps-1.5 text-white transition-opacity duration-200 ease-standard motion-reduce:transition-none [@media(prefers-reduced-transparency:reduce)]:bg-black/85",
          "opacity-0 focus-within:opacity-100 group-hover/film:opacity-100 data-[tapped]:opacity-100",
          ty("label"),
        )}
      >
        <Pressable
          type="button"
          data-testid="runway-play"
          aria-label={
            playing ? N_("Pause Runway Walk") : N_("Play Runway Walk")
          }
          onClick={toggle}
          className={clsx(
            "relative -m-1.5 flex size-7 shrink-0 items-center justify-center rounded-full hover:bg-white/15 active:bg-white/25 pointer-coarse:after:absolute pointer-coarse:after:-inset-2 pointer-coarse:after:content-['']",
            CONTROL,
          )}
        >
          {playing ? (
            <PauseMark className="text-white" />
          ) : (
            <PlayMark className="text-white" />
          )}
        </Pressable>
        <div
          data-testid="runway-scrub"
          role="slider"
          tabIndex={0}
          aria-label={N_("Seek Runway Walk")}
          aria-orientation="horizontal"
          aria-valuemin={0}
          aria-valuemax={Math.round(length)}
          aria-valuenow={second}
          aria-valuetext={tNow("{time} of {length}", {
            time: formatClock(second),
            length: formatClock(length),
          })}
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
            "group relative -my-1.5 -mx-1 flex h-7 w-16 pointer-coarse:after:absolute pointer-coarse:after:inset-x-0 pointer-coarse:after:-inset-y-2 pointer-coarse:after:content-[''] shrink-0 cursor-pointer touch-none items-center rounded-full px-1",
            FOCUS,
          )}
        >
          <span
            ref={barRef}
            className="relative block h-1 w-full rounded-full bg-white/30"
          >
            <span className="absolute inset-0 overflow-hidden rounded-full">
              <span
                ref={fillRef}
                data-testid="runway-fill"
                className="block h-1 bg-white"
                style={{ width: "0%" }}
              />
            </span>
            <span
              ref={thumbRef}
              aria-hidden="true"
              className={clsx(
                "pointer-events-none absolute top-1/2 size-2.5 -translate-x-1/2 -translate-y-1/2 rounded-full bg-white opacity-0 group-hover:opacity-100 group-focus-visible:opacity-100 [@media(pointer:coarse)]:opacity-100",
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
      </FloatingBar>
    </>
  );
}
