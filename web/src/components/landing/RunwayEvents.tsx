"use client";

import { N_, tNow } from "@/i18n/marker";
import {
  useCallback,
  useEffect,
  useRef,
  useState,
  type MutableRefObject,
} from "react";
import clsx from "clsx";
import { Container, LandingButton, SectionHeader } from "./parts";
import { EventPictures } from "./EventPictures";
import { Objects } from "./Objects";
import { OBJECTS } from "./landing-objects";
import {
  prefersReducedMotion,
  constrainedConnection,
  supportsMotion,
  watchReducedMotion,
} from "./motion/env";
import {
  EVENT_PICTURES,
  RUNWAY_EVENTS,
  eventPicture,
  eventStill,
  eventWideStill,
  type RunwayEvent,
  monthName,
} from "./runway-events";
import {
  SCRUB_MEDIUM_PX,
  portraitSrc,
  scrubSrc,
  wideSrc,
} from "./runway-clips";
import { RUNWAY_PLACEHOLDERS } from "./runway-placeholders";
import { damp, sceneProgress } from "./scenes/sceneManager";
import { CONTROL, INK, ty } from "./landing-type";

// Fashion Weeks and Runways: one pinned, full-width stage under the nav. The
// scroll moves through the real shows in calendar order and the pictures
// cross-fade; on each show's own runway the model walks toward the visitor
// frame by frame with the scroll and walks back when it goes up. The stage is
// 16:9 where the screen is wider than tall and portrait on phones and portrait
// tablets (each show has a wide walk and a portrait walk of the same look).
// The name, city and month sit bottom left with the streaming line and Remind
// Me, the counter bottom right. The stage is at least one screen tall (100lvh: the largest viewport, so it fills behind a phone's floating or collapsing toolbar and never changes height while scrolling) and has no fixed height, so no strip of the section shows under it. The track is 60svh of scroll per show plus
// 60svh; a show holds whole for the first 0.96 of its scroll and the next one
// takes over in the last 0.04 (about 20 px), scrubbed directly by the scroll (no glide). A
// scroll that stops inside that window eases to the nearer show in 300 ms, so
// at rest exactly one show is on screen at full strength. Everything the scroll drives is an opacity or a transform, so the page
// never shifts. Only the active show and its neighbours load a walk. The
// server renders the pinned stage and a swipeable gallery of stills, and a
// Reduce Motion media query shows the gallery, so the first paint is right.

/** Scroll per show and the track's extra, in svh (the slideshow's track rule). */
const PER_EVENT_SVH = 60;
const TRACK_EXTRA_SVH = 60;
/** A show holds whole for the first 0.96 of its scroll; the next takes over in the last 0.04, a dissolve of about 20 px. */
const WINDOW_START = 0.96;
/** A scroll that has stopped inside a window for this long eases to the nearer show. */
const IDLE_MS = 140;
const SETTLE_MS = 300;
/** The walk's time moves this far (seconds) before a new seek is asked for. */
const SEEK_EPSILON = 1 / 60;
/** Time constant of the follow, in seconds: the picture trails the scroll a little, never jumps. */
const FOLLOW_S = 0.1;

/** A flick coasts on iOS without a scroll event for every frame: the stage is read this many frames (about half a second) after the page last moved. */
const COAST_FRAMES = 30;

const FILL = "absolute inset-0 block size-full object-cover";

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

/** One ease in and out (smootherstep) across the window. */
function crossfade(frac: number): number {
  const u = clamp((frac - WINDOW_START) / (1 - WINDOW_START), 0, 1);
  return u * u * u * (u * (u * 6 - 15) + 10);
}

/** The pair of neighbouring shows at position `u` (in shows) and how far the second has taken over. */
function crossfadePair(u: number, count: number) {
  const from = clamp(Math.floor(u), 0, Math.max(count - 2, 0));
  const to = Math.min(from + 1, count - 1);
  return { from, to, weight: crossfade(u - from) };
}

function mayRun(): boolean {
  return (
    supportsMotion() && !prefersReducedMotion() && !constrainedConnection()
  );
}

/** What a show's walk is told on every scroll step: how far along its walk it is and whether it is on screen. */
type Walker = (frac: number, shown: boolean) => void;

/**
 * The walk of one show, scrubbed: the file is fetched whole and played from
 * memory, a keyframe every 6th frame, so a seek decodes at most six pictures. Seeks run in
 * one requestAnimationFrame loop, one at a time. `onFrame` fires when the video
 * holds a frame to show, `onFail` when the file cannot be played.
 */
function WalkVideo({
  src,
  fallback,
  seconds,
  index,
  walkers,
  className,
}: {
  src: string;
  /** A smaller file of the same walk, fetched when `src` cannot be. */
  fallback?: string;
  seconds: number;
  index: number;
  walkers: MutableRefObject<Map<number, Walker>>;
  className: string;
}) {
  const video = useRef<HTMLVideoElement>(null);
  const [drawn, setDrawn] = useState(false);
  const [broken, setBroken] = useState(false);

  useEffect(() => {
    const el = video.current;
    if (!el) return;
    const abort = new AbortController();
    let objectUrl = "";
    let raf = 0;
    let ready = false;
    let shown = false;
    let target = 0;
    let current = -1;
    let velocity = 0;
    let last = 0;
    const duration = () =>
      Number.isFinite(el.duration) && el.duration > 0 ? el.duration : seconds;
    const wanted = () => target * Math.max(0, duration() - 0.001);
    const tick = (now: number) => {
      raf = 0;
      if (!ready) return;
      const dt = Math.min(0.1, (now - last) / 1000 || 0.016);
      last = now;
      const goal = wanted();
      if (current < 0) current = goal;
      const next = damp(current, velocity, goal, dt, FOLLOW_S);
      current = next.current;
      velocity = next.velocity;
      const settled =
        Math.abs(goal - current) < SEEK_EPSILON / 2 &&
        Math.abs(velocity) < 0.02;
      if (settled) {
        current = goal;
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
    const frame = () => {
      if (shown) return;
      shown = true;
      setDrawn(true);
    };
    // iOS loads only the metadata of a video nobody has played, so the walk is ready at its metadata
    // and is primed with a muted play and pause, which loads the first picture
    const prime = () => {
      if (el.readyState >= 2 || !el.paused) return;
      el.muted = true;
      el.play()
        .then(() => el.pause())
        .catch(() => {});
    };
    // a walk that still holds no picture (a play the browser refused) is primed again, once a second, five times at most
    let reprimes = 0;
    let reprime: ReturnType<typeof setTimeout> | undefined;
    const watchPicture = () => {
      reprime = setTimeout(() => {
        if (el.readyState >= 2 || reprimes >= 5) return;
        reprimes += 1;
        prime();
        watchPicture();
      }, 1000);
    };
    const onReady = () => {
      if (!ready) {
        ready = true;
        current = -1;
        last = performance.now();
        prime();
        watchPicture();
      }
      if (
        !shown &&
        el.readyState >= 2 &&
        Math.abs(el.currentTime - wanted()) <= SEEK_EPSILON
      )
        frame();
      schedule();
    };
    const onSeeked = () => {
      frame();
      schedule();
    };
    let attempt = 0;
    const load = () => {
      // the file, then its smaller twin, then the walk is given up: a failing network never loops
      const url = attempt === 0 ? src : attempt === 1 ? fallback : undefined;
      if (!url) {
        setBroken(true);
        return;
      }
      // the whole file is fetched first and played from memory, so a seek never waits on the network
      fetch(url, { signal: abort.signal })
        .then((response) => {
          if (!response.ok) throw new Error(String(response.status));
          return response.blob();
        })
        .then((blob) => {
          if (objectUrl) URL.revokeObjectURL(objectUrl);
          objectUrl = URL.createObjectURL(blob);
          el.src = objectUrl;
          el.load();
        })
        .catch(retry);
    };
    const retry = () => {
      if (abort.signal.aborted) return;
      attempt += 1;
      load();
    };
    const onError = () => {
      if (el.getAttribute("src")) retry();
    };
    // a first touch is a gesture: it primes a walk that autoplay rules (Low Power Mode) kept from loading
    const onTouch = () => prime();
    walkers.current.set(index, (frac) => {
      target = clamp(frac, 0, 1);
      if (ready) schedule();
    });
    el.addEventListener("loadedmetadata", onReady);
    el.addEventListener("loadeddata", onReady);
    el.addEventListener("canplay", onReady);
    el.addEventListener("seeked", onSeeked);
    el.addEventListener("error", onError);
    window.addEventListener("touchstart", onTouch, { passive: true });
    load();
    return () => {
      cancelAnimationFrame(raf);
      clearTimeout(reprime);
      walkers.current.delete(index);
      window.removeEventListener("touchstart", onTouch);
      el.removeEventListener("loadedmetadata", onReady);
      el.removeEventListener("canplay", onReady);
      el.removeEventListener("loadeddata", onReady);
      el.removeEventListener("seeked", onSeeked);
      el.removeEventListener("error", onError);
      abort.abort();
      el.removeAttribute("src");
      el.load();
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [src, fallback, seconds, index, walkers]);

  if (broken) return null;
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
      data-drawn={drawn ? "" : undefined}
      className={clsx(
        "no-native-controls",
        className,
        "transition-opacity duration-300 ease-standard motion-reduce:transition-none",
        drawn ? "opacity-100" : "opacity-0",
      )}
    />
  );
}

/** The streaming line and Remind Me of a show: Remind Me goes to Get the App, where the app is. */
function Streaming({ event }: { event: RunwayEvent }) {
  return (
    <div
      data-watch=""
      className="mt-3 flex flex-wrap items-center gap-x-4 gap-y-2"
    >
      <p className={clsx(ty("body"), "m-0 font-semibold")}>
        {tNow("Streaming Exclusively on Apparule · Next Edition {month}", {
          month: monthName(event.month),
        })}
      </p>
      <LandingButton
        href="#get-the-app"
        variant="secondary"
        size="nav"
        className="border border-ln-line"
        aria-label={tNow("Remind Me about {event}", { event: event.name })}
      >
        {N_("Remind Me")}
      </LandingButton>
    </div>
  );
}

/** The pinned stage: every show is a layer, cross-faded by the scroll. */
function Stage() {
  const track = useRef<HTMLDivElement>(null);
  const stage = useRef<HTMLDivElement>(null);
  const layers = useRef<(HTMLDivElement | null)[]>([]);
  const captions = useRef<(HTMLDivElement | null)[]>([]);
  const walkers = useRef(new Map<number, Walker>());
  const counter = useRef<HTMLSpanElement>(null);
  const [active, setActive] = useState(0);
  // the shows whose walks are loaded: the active show and its neighbours only, since a phone holds a few video decoders at once and a show two away would take one from the show on screen
  const kept = {
    shows: new Set(
      [active - 1, active, active + 1].filter(
        (i) => i >= 0 && i < RUNWAY_EVENTS.length,
      ),
    ),
  };
  const [live, setLive] = useState(false);
  const [inView, setInView] = useState(false);
  // far ahead of the pin: the pictures of the first shows start loading while the visitor is still several screens away
  const [warm, setWarm] = useState(false);
  const [portrait, setPortrait] = useState(false);
  const [sizes, setSizes] = useState({ width: 0, aspect: 0 });
  const total = RUNWAY_EVENTS.length;

  useEffect(() => {
    const decide = () => setLive(mayRun());
    decide();
    return watchReducedMotion(decide);
  }, []);

  useEffect(() => {
    if (typeof window.matchMedia !== "function") return;
    const query = window.matchMedia("(orientation: portrait)");
    const read = () => {
      setPortrait(query.matches);
      const box = stage.current;
      setSizes({
        width: (box?.clientWidth ?? 0) * (window.devicePixelRatio || 1),
        aspect:
          box && box.clientHeight > 0 ? box.clientWidth / box.clientHeight : 0,
      });
    };
    read();
    query.addEventListener("change", read);
    window.addEventListener("resize", read);
    return () => {
      query.removeEventListener("change", read);
      window.removeEventListener("resize", read);
    };
  }, []);

  const settle = useRef<{
    raf: number;
    idle: ReturnType<typeof setTimeout> | undefined;
  }>({ raf: 0, idle: undefined });

  // the layers, captions and counter with show `to` taken over by `weight` from show `from`
  const paint = useCallback(
    (from: number, to: number, weight: number) => {
      RUNWAY_EVENTS.forEach((_, i) => {
        const layer = layers.current[i];
        // the show coming in fades up over the one leaving, which stays whole until it is covered, so the stage never dips dark mid cross-fade
        const shown =
          i === from ? (weight >= 0.999 ? 0 : 1) : i === to ? weight : 0;
        if (layer) {
          layer.style.opacity = shown.toFixed(3);
          layer.style.visibility = shown > 0.001 ? "visible" : "hidden";
        }
        const caption = captions.current[i];
        if (caption) {
          // the leaving caption is gone by the middle of the window and the arriving one rises after it
          const text =
            i === from
              ? 1 - clamp(weight / 0.5, 0, 1)
              : i === to
                ? clamp((weight - 0.5) / 0.5, 0, 1)
                : 0;
          caption.style.opacity = text.toFixed(3);
          caption.style.transform = `translate3d(0, ${((1 - text) * 12).toFixed(1)}px, 0)`;
          caption.style.pointerEvents = text > 0.9 ? "auto" : "none";
        }
      });
      const now = weight >= 0.5 ? to : from;
      if (counter.current)
        counter.current.textContent = `${now + 1} / ${total}`;
      setActive((previous) => (previous === now ? previous : now));
    },
    [total],
  );

  const apply = useCallback(() => {
    const trackEl = track.current;
    const stageEl = stage.current;
    if (!trackEl || !stageEl) return;
    const p = sceneProgress(trackEl, stageEl);
    // show i's walk is the scroll from i to i + 0.96 (in shows); it holds its last frame while the next show takes over
    const u = p * total;
    RUNWAY_EVENTS.forEach((_, i) => {
      walkers.current.get(i)?.(clamp((u - i) / WINDOW_START, 0, 1), true);
    });
    const pair = crossfadePair(u, total);
    const state = settle.current;
    cancelAnimationFrame(state.raf);
    clearTimeout(state.idle);
    paint(pair.from, pair.to, pair.weight);
    if (pair.weight <= 0.001 || pair.weight >= 0.999 || prefersReducedMotion())
      return;
    // stopped inside the window: ease to the nearer show
    state.idle = setTimeout(() => {
      const target = pair.weight >= 0.5 ? 1 : 0;
      const started = performance.now();
      const step = (now: number) => {
        const k = clamp((now - started) / SETTLE_MS, 0, 1);
        const eased = k < 0.5 ? 2 * k * k : 1 - 2 * (1 - k) * (1 - k);
        paint(pair.from, pair.to, pair.weight + (target - pair.weight) * eased);
        if (k < 1) state.raf = requestAnimationFrame(step);
      };
      state.raf = requestAnimationFrame(step);
    }, IDLE_MS);
  }, [total, paint]);

  useEffect(() => {
    const state = settle.current;
    return () => {
      cancelAnimationFrame(state.raf);
      clearTimeout(state.idle);
    };
  }, []);

  useEffect(() => {
    const trackEl = track.current;
    if (!trackEl || !supportsMotion()) return;
    let raf = 0;
    let near = false;
    let lastY = -1;
    let idle = 0;
    const run = () => {
      raf = 0;
      if (!near) return;
      apply();
      const y = window.scrollY;
      idle = y === lastY ? idle + 1 : 0;
      lastY = y;
      if (idle < COAST_FRAMES) schedule();
    };
    const schedule = () => {
      if (!raf) raf = requestAnimationFrame(run);
    };
    const seen = new IntersectionObserver(
      ([entry]) => {
        near = entry.isIntersecting;
        setInView(near);
        if (near) schedule();
      },
      { rootMargin: "150% 0px 150% 0px" },
    );
    seen.observe(trackEl);
    const ahead = new IntersectionObserver(
      ([entry]) => setWarm(entry.isIntersecting),
      { rootMargin: "500% 0px 500% 0px" },
    );
    ahead.observe(trackEl);
    const touched = () => {
      idle = 0;
      schedule();
    };
    window.addEventListener("scroll", touched, { passive: true });
    window.addEventListener("touchmove", touched, { passive: true });
    window.addEventListener("touchend", touched, { passive: true });
    window.addEventListener("resize", schedule);
    schedule();
    return () => {
      cancelAnimationFrame(raf);
      window.removeEventListener("touchmove", touched);
      window.removeEventListener("touchend", touched);
      seen.disconnect();
      ahead.disconnect();
      window.removeEventListener("scroll", touched);
      window.removeEventListener("resize", schedule);
    };
  }, [apply]);

  // walks that mount while the page sits still are told where they stand
  useEffect(() => {
    if (live && inView) apply();
  }, [active, live, inView, portrait, apply]);

  // a touch screen decodes MP4 in hardware, so a scrub through it takes the MP4 files
  const webm =
    typeof document !== "undefined" &&
    document.createElement("video").canPlayType('video/webm; codecs="vp9"') !==
      "" &&
    !(
      typeof window.matchMedia === "function" &&
      window.matchMedia("(pointer: coarse)").matches
    );
  const source = (
    event: RunwayEvent,
  ): { src: string; fallback?: string; seconds: number } => {
    const own = portrait
      ? portraitSrc(event.clip, event.wide, sizes.width, sizes.aspect, webm)
      : wideSrc(event.wide, sizes.width, webm);
    const small = portrait
      ? scrubSrc(event.clip, Math.min(sizes.width, SCRUB_MEDIUM_PX), webm)
      : wideSrc(event.wide, 0, webm);
    return {
      src: own,
      fallback: small === own ? undefined : small,
      // both files of a show are 10 s long
      seconds: portrait ? event.clip.seconds : event.wide.seconds,
    };
  };

  return (
    <div
      ref={track}
      data-track="fashion-weeks"
      data-events=""
      className="relative motion-reduce:hidden"
      style={{
        height: `calc(${total} * ${PER_EVENT_SVH}lvh + ${TRACK_EXTRA_SVH}lvh)`,
      }}
    >
      <div
        ref={stage}
        data-stage="fashion-weeks"
        data-active={active}
        role="group"
        // the arrow keys step from show to show while focus is in the stage (the page's own scroll does the rest)
        onKeyDown={(event) => {
          const trackEl = track.current;
          const stageEl = stage.current;
          // the picture viewer is a portal: its keys reach this handler through React, but they are the viewer's
          if (!trackEl || !stageEl || !stageEl.contains(event.target as Node))
            return;
          if (event.key !== "ArrowRight" && event.key !== "ArrowLeft") return;
          const rtl = document.documentElement.dir === "rtl";
          const by = (event.key === "ArrowRight") !== rtl ? 1 : -1;
          const next = Math.min(Math.max(active + by, 0), total - 1);
          if (next === active) return;
          event.preventDefault();
          const range = trackEl.offsetHeight - stageEl.offsetHeight;
          window.scrollTo({
            top:
              trackEl.getBoundingClientRect().top +
              window.scrollY +
              ((next + 0.5) / total) * range,
            behavior: prefersReducedMotion() ? "auto" : "smooth",
          });
        }}
        aria-roledescription={tNow("carousel")}
        aria-label={N_("Fashion weeks and runways")}
        className="sticky top-0 isolate min-h-screen overflow-hidden bg-black supports-[height:100lvh]:min-h-lvh"
      >
        {RUNWAY_EVENTS.map((event, i) => {
          const near = live && inView && kept.shows.has(i);
          const file = source(event);
          return (
            <div
              key={event.id}
              ref={(node) => {
                layers.current[i] = node;
              }}
              data-event={event.id}
              data-show={i}
              aria-label={`${event.name}, ${event.city}, ${monthName(event.month)}`}
              role="group"
              aria-roledescription={tNow("slide")}
              // only the active show is reachable
              inert={i !== active}
              className="absolute inset-0 will-change-[opacity,transform]"
              style={{
                opacity: i === 0 ? 1 : 0,
                visibility: i === 0 ? "visible" : "hidden",
                backgroundColor: RUNWAY_PLACEHOLDERS[event.art]?.tone,
                backgroundImage: `url(${RUNWAY_PLACEHOLDERS[event.art]?.blur})`,
                backgroundSize: "cover",
              }}
            >
              <picture>
                <source
                  media="(orientation: portrait)"
                  srcSet={event.clip.poster}
                />
                <img
                  src={event.wide.poster}
                  width={1280}
                  height={720}
                  alt=""
                  decoding="async"
                  loading={warm && Math.abs(i - active) <= 1 ? "eager" : "lazy"}
                  draggable={false}
                  data-scene-poster="end"
                  className={FILL}
                />
              </picture>
              {near ? (
                <WalkVideo
                  key={`${portrait ? "p" : "w"}-${file.src}`}
                  src={file.src}
                  fallback={file.fallback}
                  seconds={file.seconds}
                  index={i}
                  walkers={walkers}
                  className={FILL}
                />
              ) : null}
              <div
                aria-hidden="true"
                className="pointer-events-none absolute inset-x-0 bottom-0 h-3/5 bg-gradient-to-t from-black/75 via-black/50 to-transparent"
              />
              <div
                ref={(node) => {
                  captions.current[i] = node;
                }}
                data-caption=""
                className="absolute inset-x-5 bottom-[calc(1.25rem_+_100lvh_-_100svh)] flex flex-col text-white will-change-[opacity,transform] min-[744px]:inset-x-10 min-[744px]:bottom-[calc(2.5rem_+_100lvh_-_100svh)] min-[1180px]:max-w-[min(640px,52vw)] pe-24 min-[1180px]:pe-0"
                style={{ opacity: i === 0 ? 1 : 0 }}
              >
                <h3
                  className={clsx(
                    ty("section", INK.onMedia),
                    "mt-1 text-balance",
                  )}
                >
                  {event.name}
                </h3>
                <p className={clsx(ty("body", INK.onMedia), "m-0 mt-1")}>
                  {event.city}
                  {event.venue ? ` · ${event.venue}` : ""}
                </p>
                <StreamingOnMedia
                  event={event}
                  eager={warm && Math.abs(i - active) <= 1}
                />
              </div>
            </div>
          );
        })}
        <div
          aria-live="polite"
          className={clsx(
            "pointer-events-none absolute bottom-[calc(1.25rem_+_100lvh_-_100svh)] end-5 flex items-center rounded-full bg-black/55 px-3 py-1.5 min-[744px]:bottom-[calc(2.5rem_+_100lvh_-_100svh)] min-[744px]:end-10",
          )}
        >
          <span
            ref={counter}
            data-testid="fashion-progress"
            className={clsx(ty("label", INK.onMedia), "tabular-nums")}
          >
            1 / {total}
          </span>
        </div>
      </div>
    </div>
  );
}

/** The streaming line on the picture: white on the scrim, Remind Me as a light pill. */
function StreamingOnMedia({
  event,
  eager,
}: {
  event: RunwayEvent;
  eager: boolean;
}) {
  return (
    <div
      data-watch=""
      className="mt-3 flex flex-wrap items-center gap-x-4 gap-y-2"
    >
      <p className={clsx(ty("body", INK.onMedia), "m-0 font-semibold")}>
        {tNow("Streaming Exclusively on Apparule · Next Edition {month}", {
          month: monthName(event.month),
        })}
      </p>
      <div className="flex flex-col items-start gap-3 min-[744px]:flex-row min-[744px]:items-center">
        <a
          href="#get-the-app"
          aria-label={tNow("Remind Me about {event}", { event: event.name })}
          className={clsx(
            "inline-flex h-10 pointer-coarse:h-11 min-w-11 items-center justify-center rounded-(--ln-radius-button) bg-white/90 px-5 text-black hover:bg-white active:bg-white/80",
            ty("button"),
            CONTROL,
          )}
        >
          {N_("Remind Me")}
        </a>
        <EventPictures event={event} eager={eager} />
      </div>
    </div>
  );
}

/** The Reduce Motion gallery: one still card per show, swiped or scrolled across. */
function Gallery() {
  const total = RUNWAY_EVENTS.length;
  return (
    <div data-gallery="" className="hidden motion-reduce:block">
      <ul
        aria-label={N_("Fashion weeks and runways")}
        className="m-0 flex list-none snap-x snap-mandatory gap-4 overflow-x-auto p-0 pb-4"
      >
        {RUNWAY_EVENTS.map((event, i) => (
          <li
            key={event.id}
            data-gallery-card={event.id}
            className="flex w-[300px] shrink-0 snap-start flex-col overflow-hidden rounded-3xl border border-ln-line bg-ln-ground min-[640px]:w-[480px] min-[1024px]:w-[760px]"
          >
            <picture>
              <source
                media="(min-width: 640px)"
                srcSet={eventWideStill(event.art)}
              />
              <img
                src={eventStill(event.art)}
                width={720}
                height={1280}
                alt={tNow(
                  "A generated look, {look}, on a runway styled after {event}",
                  { look: event.look, event: event.name },
                )}
                loading="lazy"
                decoding="async"
                draggable={false}
                data-event-still=""
                className="block aspect-[9/16] w-full object-cover min-[640px]:aspect-video"
              />
            </picture>
            <div className="p-4 min-[744px]:p-5">
              <p className={clsx(ty("eyebrow"), "m-0")}>
                {i + 1} / {total}
              </p>
              <h3 className={clsx(ty("section"), "mt-1 text-balance")}>
                {event.name}
              </h3>
              <p className={clsx(ty("body"), "m-0 mt-1")}>
                {event.city}
                {event.venue ? ` · ${event.venue}` : ""}
              </p>
              <Streaming event={event} />
              <ul
                className="m-0 mt-4 grid list-none grid-cols-4 gap-2 p-0"
                aria-label={tNow("{event}, around the venue", {
                  event: event.name,
                })}
              >
                {EVENT_PICTURES.map((picture) => (
                  <li key={picture.kind} className="min-w-0">
                    <img
                      src={eventPicture(event.art, picture.kind)}
                      width={600}
                      height={400}
                      alt={tNow("{label}, a generated picture for {event}", {
                        label: tNow(picture.label),
                        event: event.name,
                      })}
                      loading="lazy"
                      decoding="async"
                      draggable={false}
                      className="aspect-[3/2] w-full rounded-lg object-cover"
                    />
                  </li>
                ))}
              </ul>
            </div>
          </li>
        ))}
      </ul>
    </div>
  );
}

export function RunwayEvents() {
  return (
    <section
      id="fashion-weeks"
      aria-labelledby="fashion-weeks-heading"
      data-section=""
      data-ground="sand"
      className="relative flex min-h-screen w-full scroll-mt-(--landing-nav-h) flex-col justify-center bg-ln-ground text-ln-text pt-16 supports-[height:100svh]:min-h-svh min-[744px]:pt-24 min-[1180px]:pt-32 motion-reduce:pb-16 motion-reduce:min-[744px]:pb-24 motion-reduce:min-[1180px]:pb-32"
    >
      <Objects items={OBJECTS.events} />
      <Container className="relative z-10">
        <SectionHeader
          title={N_("Fashion Weeks and Runways")}
          titleId="fashion-weeks-heading"
          pattern="centred"
        />
      </Container>
      <div className="mt-10">
        <Stage />
        <Container>
          <Gallery />
        </Container>
      </div>
    </section>
  );
}
