"use client";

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
  slowConnection,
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
} from "./runway-events";
import { scrubSrc, wideSrc } from "./runway-clips";
import { damp, sceneProgress } from "./scenes/sceneManager";
import { CONTROL, INK, ty } from "./landing-type";

// Fashion Weeks and Runways: one pinned, full-width stage under the nav. The
// scroll moves through the real shows in calendar order and the pictures
// cross-fade; on each show's own runway the model walks toward the visitor
// frame by frame with the scroll and walks back when it goes up. The stage is
// 16:9 where the screen is wider than tall and portrait on phones and portrait
// tablets (each show has a wide walk and a portrait walk of the same look).
// The name, city and month sit bottom left with the streaming line and Remind
// Me, the counter bottom right. The track is 60svh of scroll per show plus
// 60svh; the move between two shows is one smootherstep over 0.3 of a show,
// followed by a short critically damped glide so a wheel notch eases too.
// Everything the scroll drives is an opacity or a transform, so the page
// never shifts. Only the active show and its neighbours load a walk. The
// server renders the pinned stage and a swipeable gallery of stills, and a
// Reduce Motion media query shows the gallery, so the first paint is right.

/** Scroll per show and the track's extra, in svh (the slideshow's track rule). */
const PER_EVENT_SVH = 60;
const TRACK_EXTRA_SVH = 60;
/** A caption is fully shown within 0.34 of a show of its own and gone from 0.5, the middle of the cross-fade. */
const TEXT_START = 0.5;
const TEXT_SPAN = 0.16;
/** The cross-fade runs between 0.35 and 0.65 of the way from one show to the next. */
const CROSSFADE_START = 0.35;
const CROSSFADE_SPAN = 0.3;
/** Time constant of the glide that carries the cross-fade between scroll steps, in seconds. */
const GLIDE_S = 0.12;
/** The walk's time moves this far (seconds) before a new seek is asked for. */
const SEEK_EPSILON = 1 / 60;
/** Time constant of the follow, in seconds: the picture trails the scroll a little, never jumps. */
const FOLLOW_S = 0.1;

const STAGE_HEIGHT = "100svh";

const FILL = "absolute inset-0 block size-full object-cover";

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

/** One ease in and out (smootherstep) for the whole move between two shows. */
function crossfade(frac: number): number {
  const u = clamp((frac - CROSSFADE_START) / CROSSFADE_SPAN, 0, 1);
  return u * u * u * (u * (u * 6 - 15) + 10);
}

/** The pair of neighbouring shows at position `t` (in shows) and how far the second has taken over. */
function crossfadePair(t: number, count: number) {
  const from = clamp(Math.floor(t), 0, Math.max(count - 2, 0));
  const to = Math.min(from + 1, count - 1);
  return { from, to, weight: crossfade(t - from) };
}

function mayRun(): boolean {
  return supportsMotion() && !prefersReducedMotion() && !slowConnection();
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
  seconds,
  index,
  walkers,
  className,
}: {
  src: string;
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
    const onReady = () => {
      if (ready) return;
      ready = true;
      current = -1;
      if (Math.abs(el.currentTime - wanted()) <= SEEK_EPSILON) frame();
      last = performance.now();
      schedule();
    };
    const onSeeked = () => {
      frame();
      schedule();
    };
    const onError = () => setBroken(true);
    walkers.current.set(index, (frac) => {
      target = clamp(frac, 0, 1);
      if (ready) schedule();
    });
    el.addEventListener("loadeddata", onReady);
    el.addEventListener("seeked", onSeeked);
    el.addEventListener("error", onError);
    // the whole file is fetched first and played from memory, so a seek never waits on the network
    fetch(src, { signal: abort.signal })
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
        if (!abort.signal.aborted) setBroken(true);
      });
    return () => {
      cancelAnimationFrame(raf);
      walkers.current.delete(index);
      el.removeEventListener("loadeddata", onReady);
      el.removeEventListener("seeked", onSeeked);
      el.removeEventListener("error", onError);
      abort.abort();
      el.removeAttribute("src");
      el.load();
      if (objectUrl) URL.revokeObjectURL(objectUrl);
    };
  }, [src, seconds, index, walkers]);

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
        Streaming Exclusively on Apparule · Next Edition {event.month}
      </p>
      <LandingButton
        href="#get-the-app"
        variant="secondary"
        size="nav"
        className="border border-ln-line"
        aria-label={`Remind Me about ${event.name}`}
      >
        Remind Me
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
  const [live, setLive] = useState(false);
  const [inView, setInView] = useState(false);
  const [portrait, setPortrait] = useState(false);
  const [sizes, setSizes] = useState({ width: 0 });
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
      setSizes({
        width:
          (stage.current?.clientWidth ?? 0) * (window.devicePixelRatio || 1),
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

  const glide = useRef({
    t: Number.NaN,
    velocity: 0,
    target: 0,
    last: 0,
    raf: 0,
  });

  // the layers, captions and counter at position `t` (in shows, 0 is the first show's middle)
  const draw = useCallback(
    (t: number) => {
      const tc = clamp(t, 0, total - 1);
      const pair = crossfadePair(t, total);
      RUNWAY_EVENTS.forEach((_, i) => {
        const layer = layers.current[i];
        // the show coming in fades up over the one leaving, which stays whole until it is covered, so the stage never dips dark mid cross-fade
        const weight =
          i === pair.from
            ? pair.weight >= 0.999
              ? 0
              : 1
            : i === pair.to
              ? pair.weight
              : 0;
        if (layer) {
          layer.style.opacity = weight.toFixed(3);
          layer.style.visibility = weight > 0.001 ? "visible" : "hidden";
        }
        const caption = captions.current[i];
        if (caption) {
          const distance = Math.abs(tc - i);
          const shown = clamp((TEXT_START - distance) / TEXT_SPAN, 0, 1);
          caption.style.opacity = shown.toFixed(3);
          caption.style.transform = `translate3d(0, ${((1 - shown) * 12).toFixed(1)}px, 0)`;
          caption.style.pointerEvents = shown > 0.9 ? "auto" : "none";
        }
      });
      const now = Math.round(tc);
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
    // the walks play one after another: show i's walk is the scroll from i to i + 1 (in shows)
    const u = p * total;
    const g = glide.current;
    g.target = u - 0.5;
    RUNWAY_EVENTS.forEach((_, i) => {
      walkers.current.get(i)?.(clamp(u - i, 0, 1), true);
    });
    if (Number.isNaN(g.t) || prefersReducedMotion()) {
      g.t = g.target;
      g.velocity = 0;
      draw(g.t);
      return;
    }
    if (g.raf) return;
    g.last = performance.now();
    const step = (now: number) => {
      g.raf = 0;
      const dt = Math.min(0.1, (now - g.last) / 1000 || 0.016);
      g.last = now;
      const next = damp(g.t, g.velocity, g.target, dt, GLIDE_S);
      g.t = next.current;
      g.velocity = next.velocity;
      const settled =
        Math.abs(g.target - g.t) < 0.0005 && Math.abs(g.velocity) < 0.001;
      if (settled) {
        g.t = g.target;
        g.velocity = 0;
      }
      draw(g.t);
      if (!settled) g.raf = requestAnimationFrame(step);
    };
    g.raf = requestAnimationFrame(step);
  }, [total, draw]);

  useEffect(() => {
    const g = glide.current;
    return () => cancelAnimationFrame(g.raf);
  }, []);

  useEffect(() => {
    const trackEl = track.current;
    if (!trackEl || !supportsMotion()) return;
    let raf = 0;
    let near = false;
    const run = () => {
      raf = 0;
      if (near) apply();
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
    window.addEventListener("scroll", schedule, { passive: true });
    window.addEventListener("resize", schedule);
    schedule();
    return () => {
      cancelAnimationFrame(raf);
      seen.disconnect();
      window.removeEventListener("scroll", schedule);
      window.removeEventListener("resize", schedule);
    };
  }, [apply]);

  // walks that mount while the page sits still are told where they stand
  useEffect(() => {
    if (live && inView) apply();
  }, [active, live, inView, portrait, apply]);

  const webm =
    typeof document !== "undefined" &&
    document.createElement("video").canPlayType('video/webm; codecs="vp9"') !==
      "";
  const source = (event: RunwayEvent): { src: string; seconds: number } =>
    portrait
      ? {
          src: scrubSrc(event.clip, sizes.width, webm),
          seconds: event.clip.seconds,
        }
      : {
          src: wideSrc(event.wide, sizes.width, webm),
          seconds: event.wide.seconds,
        };

  return (
    <div
      ref={track}
      data-track="fashion-weeks"
      data-events=""
      className="relative motion-reduce:hidden"
      style={{
        height: `calc(${total} * ${PER_EVENT_SVH}svh + ${TRACK_EXTRA_SVH}svh)`,
      }}
    >
      <div
        ref={stage}
        data-stage="fashion-weeks"
        data-active={active}
        role="group"
        aria-roledescription="carousel"
        aria-label="Fashion weeks and runways"
        className="sticky top-0 isolate h-screen overflow-hidden bg-black"
        style={{ height: STAGE_HEIGHT }}
      >
        {RUNWAY_EVENTS.map((event, i) => {
          const near = live && inView && Math.abs(i - active) <= 1;
          const file = source(event);
          return (
            <div
              key={event.id}
              ref={(node) => {
                layers.current[i] = node;
              }}
              data-event={event.id}
              data-show={i}
              aria-label={`${event.name}, ${event.city}, ${event.month}`}
              role="group"
              aria-roledescription="slide"
              // only the active show is reachable
              inert={i !== active}
              className="absolute inset-0 will-change-[opacity,transform]"
              style={{
                opacity: i === 0 ? 1 : 0,
                visibility: i === 0 ? "visible" : "hidden",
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
                  loading="lazy"
                  draggable={false}
                  data-scene-poster="end"
                  className={FILL}
                />
              </picture>
              {near ? (
                <WalkVideo
                  key={`${portrait ? "p" : "w"}-${file.src}`}
                  src={file.src}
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
                className="absolute inset-x-5 bottom-5 flex flex-col text-white will-change-[opacity,transform] min-[744px]:inset-x-10 min-[744px]:bottom-10 min-[1180px]:max-w-[min(640px,52vw)] pe-24 min-[1180px]:pe-0"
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
                <StreamingOnMedia event={event} />
              </div>
            </div>
          );
        })}
        <div
          aria-live="polite"
          className={clsx(
            "pointer-events-none absolute bottom-5 end-5 flex items-center rounded-full bg-black/55 px-3 py-1.5 min-[744px]:bottom-10 min-[744px]:end-10",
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
function StreamingOnMedia({ event }: { event: RunwayEvent }) {
  return (
    <div
      data-watch=""
      className="mt-3 flex flex-wrap items-center gap-x-4 gap-y-2"
    >
      <p className={clsx(ty("body", INK.onMedia), "m-0 font-semibold")}>
        Streaming Exclusively on Apparule · Next Edition {event.month}
      </p>
      <div className="flex flex-col items-start gap-3 min-[744px]:flex-row min-[744px]:items-center">
        <a
          href="#get-the-app"
          aria-label={`Remind Me about ${event.name}`}
          className={clsx(
            "inline-flex h-10 min-w-11 items-center justify-center rounded-(--ln-radius-button) bg-white/90 px-5 text-black hover:bg-white active:bg-white/80",
            ty("button"),
            CONTROL,
          )}
        >
          Remind Me
        </a>
        <EventPictures event={event} />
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
        aria-label="Fashion weeks and runways"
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
                alt={`A generated look, ${event.look}, on a runway styled after ${event.name}`}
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
                aria-label={`${event.name}, around the venue`}
              >
                {EVENT_PICTURES.map((picture) => (
                  <li key={picture.kind} className="min-w-0">
                    <img
                      src={eventPicture(event.art, picture.kind)}
                      width={600}
                      height={400}
                      alt={`${picture.label}, a generated picture for ${event.name}`}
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
      <span data-morph="start" aria-hidden="true" />
      <span data-morph="end" aria-hidden="true" />
      <Objects items={OBJECTS.events} />
      <Container className="relative z-10">
        <SectionHeader
          title="Fashion Weeks and Runways"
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
