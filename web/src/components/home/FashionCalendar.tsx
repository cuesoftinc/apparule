"use client";

// Fashion Weeks and Runways (C46): a picture slideshow. The section pins and
// scrolling moves through one full-bleed empty-runway picture per event; only
// the event's name, city and dates sit on it, and the walking model's clip is
// scrubbed by the same scroll progress. Reduce Motion, and the first paint
// before hydration, show a swipeable gallery of the same pictures with no
// walker. Rows and walker grades come from data/fashion-events.ts; every
// picture is a labelled illustration.
import {
  useEffect,
  useRef,
  useState,
  useSyncExternalStore,
  type Ref,
} from "react";
import {
  dateLine,
  eventLocation,
  eventSlug,
  slideshowEvents,
  walkerGrade,
  type FashionEvent,
} from "@/data/fashion-events";

const ASSET_DIR = "/landing/fashion-weeks";
const REDUCE_QUERY = "(prefers-reduced-motion: reduce)";
const EAGER_COUNT = 2;
// Slides within this many places of the active one hold a picture in the DOM.
const PICTURE_WINDOW = 2;
// Stage height and the sticky offset leave the marketing nav (h-16) in view.
const STAGE_HEIGHT = "calc(100svh - 4rem)";
const NAV_FALLBACK_PX = 64;
// Scroll units are slides: a picture is full at |d| <= 0.35 and gone at 0.65.
const FADE_START = 0.65;
const FADE_SPAN = 0.3;
const TEXT_START = 0.38;
const TEXT_SPAN = 0.14;
// The picture drifts from 4% to 9% larger while it is on stage.
const DRIFT_MIN = 1.04;
const DRIFT_SPAN = 0.05;

// Layout spec: from lg the caption sits bottom left and the counter and the
// pill bottom right; on phones and tablets the counter sits top left, the pill
// top right and the caption at the bottom.
const CAPTION_BOX =
  "absolute inset-x-5 bottom-5 z-30 flex flex-col gap-1 text-white lg:inset-x-auto lg:bottom-10 lg:left-12 lg:max-w-[min(520px,40vw)]";
const META_ROW =
  "absolute inset-x-5 top-5 z-30 flex items-center justify-between text-micro text-white/80 lg:inset-x-auto lg:bottom-10 lg:right-12 lg:top-auto lg:justify-end lg:gap-4";
// Walker box is 9:16, centred on the runway centre line. The subject spans
// 88.5% of the clip and her feet sit at 95.3% of it, so the box top and height
// put the feet at 90% of the stage and her height at 60% on phones and tablets,
// and the feet at 88% and her height at 68% from lg.
const WALKER_BOX =
  "pointer-events-none absolute left-1/2 top-[25.37%] z-20 aspect-[9/16] h-[67.81%] -translate-x-1/2 lg:top-[14.76%] lg:h-[76.84%]";
// Soft elliptical ground shadow centred on the feet line inside the walker box.
const GROUND_SHADOW =
  "absolute left-1/2 top-[95.31%] h-[4.6%] w-[36%] -translate-x-1/2 -translate-y-1/2 bg-[radial-gradient(closest-side,rgb(0_0_0/0.38),transparent)] blur-[6px]";
const SCRIM_TOP =
  "pointer-events-none absolute inset-x-0 top-0 z-10 h-24 bg-gradient-to-b from-black/40 to-transparent lg:hidden";
const SCRIM_BOTTOM =
  "pointer-events-none absolute inset-x-0 bottom-0 z-10 h-1/4 bg-gradient-to-t from-black/55 to-transparent lg:inset-x-auto lg:left-0 lg:h-2/5 lg:w-3/5 lg:bg-[radial-gradient(ellipse_at_bottom_left,rgb(0_0_0/0.55),transparent_70%)]";

function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

function pad(value: number): string {
  return String(value).padStart(2, "0");
}

function subscribeReduced(onChange: () => void): () => void {
  if (typeof window.matchMedia !== "function") return () => {};
  const query = window.matchMedia(REDUCE_QUERY);
  query.addEventListener("change", onChange);
  return () => query.removeEventListener("change", onChange);
}

function reducedSnapshot(): boolean {
  return (
    typeof window.matchMedia === "function" &&
    window.matchMedia(REDUCE_QUERY).matches
  );
}

// The server and the hydration pass render the gallery; the pinned slideshow
// takes over once the client knows motion is allowed.
function usePrefersReducedMotion(): boolean {
  return useSyncExternalStore(subscribeReduced, reducedSnapshot, () => true);
}

function Picture({
  event,
  index,
  className,
}: {
  event: FashionEvent;
  index: number;
  className?: string;
}) {
  const slug = eventSlug(event.name);
  const eager = index < EAGER_COUNT;
  return (
    // eslint-disable-next-line @next/next/no-img-element -- pre-sized WebP variants served as static files; the image optimizer is off on the live deploy
    <img
      src={`${ASSET_DIR}/${slug}-1280.webp`}
      srcSet={`${ASSET_DIR}/${slug}-1280.webp 1280w, ${ASSET_DIR}/${slug}.webp 2048w`}
      sizes="100vw"
      width={1280}
      height={720}
      alt={`Illustration for ${event.name}`}
      loading={eager ? "eager" : "lazy"}
      fetchPriority={eager ? "low" : undefined}
      decoding="async"
      draggable={false}
      className={`absolute inset-0 size-full object-cover ${className ?? ""}`}
    />
  );
}

function Caption({
  event,
  today,
  textRef,
}: {
  event: FashionEvent;
  today: string;
  textRef?: Ref<HTMLDivElement>;
}) {
  return (
    <div ref={textRef} data-testid="fashion-caption" className={CAPTION_BOX}>
      <h3 className="text-title font-medium lg:text-title-lg">{event.name}</h3>
      <p className="flex flex-wrap items-baseline gap-x-2 text-body text-white/80">
        <span>{eventLocation(event)}</span>
        <span className="before:mr-2 before:text-white/50 before:content-['·']">
          {dateLine(event, today)}
        </span>
      </p>
    </div>
  );
}

function Meta({
  position,
  total,
  barRef,
}: {
  position: number;
  total: number;
  barRef?: Ref<HTMLDivElement>;
}) {
  return (
    <div
      aria-hidden={barRef ? "true" : undefined}
      data-testid="fashion-meta"
      className={META_ROW}
    >
      <div className="flex items-center gap-3">
        <span className="tabular-nums" data-testid="fashion-progress">
          {pad(position)} / {total}
        </span>
        {barRef ? (
          <div
            data-testid="fashion-bar"
            className="h-px w-16 bg-white/25 lg:w-28"
          >
            <div
              ref={barRef}
              className="h-full origin-left scale-x-0 bg-white/80"
            />
          </div>
        ) : null}
      </div>
      <span className="rounded-pill border border-white/30 px-2 py-0.5">
        Illustration
      </span>
    </div>
  );
}

function Gallery({ events, today }: { events: FashionEvent[]; today: string }) {
  return (
    <div
      role="region"
      aria-label="Fashion weeks gallery"
      tabIndex={0}
      data-testid="fashion-gallery"
      className="snap-x snap-mandatory overflow-x-auto overscroll-x-contain px-4 py-10 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-brand-mark md:px-8"
    >
      <ul className="flex w-max gap-3">
        {events.map((event, index) => (
          <li
            key={event.name}
            data-testid="fashion-slide"
            className="relative h-[min(72svh,640px)] w-[82vw] max-w-[960px] shrink-0 snap-center overflow-hidden rounded-card bg-black md:w-[min(86vw,960px)]"
          >
            <Picture event={event} index={index} />
            <div aria-hidden="true" className={SCRIM_TOP} />
            <div aria-hidden="true" className={SCRIM_BOTTOM} />
            <Caption event={event} today={today} />
            <Meta position={index + 1} total={events.length} />
          </li>
        ))}
      </ul>
    </div>
  );
}

function Pinned({ events, today }: { events: FashionEvent[]; today: string }) {
  const total = events.length;
  const trackRef = useRef<HTMLDivElement>(null);
  const stageRef = useRef<HTMLDivElement>(null);
  const pictureRefs = useRef<(HTMLDivElement | null)[]>([]);
  const textRefs = useRef<(HTMLDivElement | null)[]>([]);
  const videoRef = useRef<HTMLVideoElement>(null);
  const barRef = useRef<HTMLDivElement>(null);
  const [active, setActive] = useState(0);
  const grade = walkerGrade(events[active]?.name ?? "");

  useEffect(() => {
    const track = trackRef.current;
    const stage = stageRef.current;
    const video = videoRef.current;
    if (!track || !stage) return;

    let frame = 0;
    let lastActive = 0;
    let wanted = 0;
    let pinTop = NAV_FALLBACK_PX;

    const seek = () => {
      if (!video || !Number.isFinite(video.duration)) return;
      if (Math.abs(video.currentTime - wanted) > 0.02) {
        video.currentTime = wanted;
      }
    };

    const apply = () => {
      frame = 0;
      const range = track.offsetHeight - stage.offsetHeight;
      if (range <= 0) return;
      const progress = clamp(
        (pinTop - track.getBoundingClientRect().top) / range,
        0,
        1,
      );
      const t = progress * (total - 1);

      for (let i = 0; i < total; i++) {
        const d = t - i;
        const distance = Math.abs(d);
        const picture = pictureRefs.current[i];
        const text = textRefs.current[i];
        if (picture) {
          const opacity = clamp((FADE_START - distance) / FADE_SPAN, 0, 1);
          picture.style.opacity = String(opacity);
          if (opacity > 0) {
            const drift =
              DRIFT_MIN + (DRIFT_SPAN * (d + FADE_START)) / (2 * FADE_START);
            picture.style.transform = `scale(${drift.toFixed(4)})`;
          }
        }
        if (text) {
          const opacity = clamp((TEXT_START - distance) / TEXT_SPAN, 0, 1);
          text.style.opacity = String(opacity);
          text.style.transform = `translate3d(0, ${(-d * 40).toFixed(1)}px, 0)`;
        }
      }

      if (video && Number.isFinite(video.duration)) {
        wanted = (t % 1) * video.duration;
        if (!video.seeking) seek();
      }
      if (barRef.current) {
        barRef.current.style.transform = `scaleX(${progress.toFixed(4)})`;
      }

      const next = Math.round(t);
      if (next !== lastActive) {
        lastActive = next;
        setActive(next);
      }
    };

    const schedule = () => {
      if (!frame) frame = requestAnimationFrame(apply);
    };
    const measure = () => {
      const top = parseFloat(getComputedStyle(stage).top);
      pinTop = Number.isFinite(top) ? top : NAV_FALLBACK_PX;
      schedule();
    };

    measure();
    window.addEventListener("scroll", schedule, { passive: true });
    window.addEventListener("resize", measure);
    video?.addEventListener("loadedmetadata", schedule);
    video?.addEventListener("seeked", seek);
    return () => {
      if (frame) cancelAnimationFrame(frame);
      window.removeEventListener("scroll", schedule);
      window.removeEventListener("resize", measure);
      video?.removeEventListener("loadedmetadata", schedule);
      video?.removeEventListener("seeked", seek);
    };
  }, [total]);

  return (
    <div
      ref={trackRef}
      data-testid="fashion-track"
      style={{ height: `calc(${total} * ${STAGE_HEIGHT})` }}
    >
      <div
        ref={stageRef}
        data-testid="fashion-stage"
        style={{ height: STAGE_HEIGHT }}
        className="sticky top-16 isolate overflow-hidden bg-black"
      >
        <ol className="absolute inset-0 m-0 list-none p-0">
          {events.map((event, index) => (
            <li
              key={event.name}
              data-testid="fashion-slide"
              className="absolute inset-0"
            >
              <div
                data-testid="fashion-picture"
                ref={(node) => {
                  pictureRefs.current[index] = node;
                }}
                className={`absolute inset-0 z-0 will-change-[opacity,transform] ${
                  Math.abs(index - active) > PICTURE_WINDOW ? "hidden" : ""
                } ${index === 0 ? "opacity-100" : "opacity-0"}`}
              >
                <Picture event={event} index={index} />
              </div>
              <Caption
                event={event}
                today={today}
                textRef={(node) => {
                  textRefs.current[index] = node;
                }}
              />
            </li>
          ))}
        </ol>
        <div aria-hidden="true" className={SCRIM_TOP} />
        <div aria-hidden="true" className={SCRIM_BOTTOM} />
        <div data-testid="fashion-walker" className={WALKER_BOX}>
          <div
            aria-hidden="true"
            data-testid="fashion-shadow"
            className={GROUND_SHADOW}
          />
          <video
            ref={videoRef}
            aria-hidden="true"
            tabIndex={-1}
            muted
            playsInline
            preload="auto"
            disablePictureInPicture
            disableRemotePlayback
            poster={`${ASSET_DIR}/walker-poster.webp`}
            data-grade={grade}
            style={{ filter: grade }}
            className="relative size-full object-contain transition-[filter] duration-700 ease-out"
          >
            <source
              src={`${ASSET_DIR}/walker.mov`}
              type='video/quicktime; codecs="hvc1"'
            />
            <source src={`${ASSET_DIR}/walker.webm`} type="video/webm" />
          </video>
        </div>
        <Meta position={active + 1} total={total} barRef={barRef} />
      </div>
    </div>
  );
}

export function FashionCalendar({ today }: { today: string }) {
  const events = slideshowEvents(today);
  const reduced = usePrefersReducedMotion();

  return (
    <section
      id="fashion-weeks"
      aria-labelledby="fashion-weeks-heading"
      className="relative w-full scroll-mt-16"
    >
      <h2 id="fashion-weeks-heading" className="sr-only">
        Fashion Weeks and Runways
      </h2>
      {reduced ? (
        <Gallery events={events} today={today} />
      ) : (
        <Pinned events={events} today={today} />
      )}
    </section>
  );
}
