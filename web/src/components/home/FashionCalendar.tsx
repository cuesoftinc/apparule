"use client";

// Fashion Weeks and Runways (C46): a picture slideshow. The section pins and
// scrolling moves through one full-bleed empty-runway picture per event; only
// the event's name, city and dates sit on it, and the walking model's clip is
// scrubbed by the same scroll progress. The server and the first paint render
// the pinned stage for everyone; Reduce Motion swaps in a swipeable gallery of
// the same pictures with no walker (Figma Gallery Desktop and Phone). Rows,
// walker anchors and grades come from data/fashion-events.ts; every picture is
// a labelled illustration.
import {
  useEffect,
  useRef,
  useState,
  useSyncExternalStore,
  type CSSProperties,
  type Ref,
} from "react";
import {
  blendAnchors,
  dateLine,
  eventLocation,
  eventSlug,
  shadowOpacity,
  slideshowEvents,
  walkerAnchor,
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
// Pictures are 16:9; the walker's x is a percent of the picture width.
const PICTURE_RATIO = 16 / 9;

// Layout spec: from lg the caption sits bottom left and the counter and the
// pill bottom right; on phones and tablets the counter sits top left, the pill
// top right and the caption at the bottom.
const CAPTION_BOX =
  "absolute inset-x-5 bottom-5 z-30 flex flex-col gap-1 text-white lg:inset-x-auto lg:bottom-10 lg:left-12 lg:max-w-[min(520px,40vw)]";
const META_ROW =
  "absolute inset-x-5 top-5 z-30 flex items-center justify-between text-micro text-white/80 lg:inset-x-auto lg:bottom-10 lg:right-12 lg:top-auto lg:justify-end lg:gap-4";
// Walker box is 9:16, centred on the runway axis of the active picture
// (--walker-x, set per scroll position). The subject spans 88.5% of the clip
// and her feet sit at 95.3% of it, so the box top and height put the feet at
// 90% of the stage and her height at 60% on phones and tablets, and the feet at
// 88% and her height at 68% from lg (--feet-y on the stage).
const WALKER_BOX =
  "pointer-events-none absolute left-[var(--walker-x)] top-[25.37%] z-20 aspect-[9/16] h-[67.81%] -translate-x-1/2 lg:top-[14.76%] lg:h-[76.84%]";
const STAGE_BOX =
  "sticky top-16 isolate overflow-hidden bg-black [--feet-y:90%] lg:[--feet-y:88%]";
// The picture scales about her feet, so the floor under them never slides.
const PICTURE_ORIGIN = "origin-[var(--walker-x)_var(--feet-y)]";
// Ground shadow on the feet line inside the walker box: a wide soft ellipse
// and a tight contact ellipse in a dark warm tint; the box opacity is scaled
// from the floor's luminance.
const GROUND_SHADOW =
  "pointer-events-none absolute left-1/2 top-[95.31%] h-[4.6%] w-[36%] -translate-x-1/2 -translate-y-1/2";
const SHADOW_SOFT =
  "absolute inset-0 rounded-[50%] bg-[radial-gradient(closest-side,rgb(14_8_4/0.8),transparent)] blur-[8px]";
const SHADOW_CONTACT =
  "absolute left-1/2 top-1/2 h-[36%] w-[48%] -translate-x-1/2 -translate-y-1/2 rounded-[50%] bg-[radial-gradient(closest-side,rgb(14_8_4/1),transparent)] blur-[2px]";
const SCRIM_TOP =
  "pointer-events-none absolute inset-x-0 top-0 z-10 h-24 bg-gradient-to-b from-black/40 to-transparent lg:hidden";
const SCRIM_BOTTOM =
  "pointer-events-none absolute inset-x-0 bottom-0 z-10 h-1/4 bg-gradient-to-t from-black/55 to-transparent lg:inset-x-auto lg:left-0 lg:h-2/5 lg:w-3/5 lg:bg-[radial-gradient(ellipse_at_bottom_left,rgb(0_0_0/0.55),transparent_70%)]";

// Reduce Motion gallery (Figma Gallery Desktop and Phone, Light and Dark):
// cards are 960x540 from lg and 300x460 on phones; the counter with its
// hairline bar sits top left, the Illustration pill top right and the caption
// bottom left at every width; the scroll-progress indicator sits under the
// carousel.
const CARD_BOX =
  "relative h-[460px] w-[300px] shrink-0 snap-start overflow-hidden rounded-3xl bg-black sm:w-[480px] lg:h-[540px] lg:w-[960px]";
const CARD_SCRIM_BOTTOM =
  "pointer-events-none absolute inset-x-0 bottom-0 z-10 h-[230px] bg-gradient-to-b from-[#1e2433]/0 to-[#1e2433] opacity-72 lg:h-[297px]";
const CARD_SCRIM_TOP =
  "pointer-events-none absolute inset-x-0 top-0 z-10 h-[138px] bg-gradient-to-b from-[#1e2433] via-[#1e2433] via-45% to-[#1e2433]/0 opacity-70 lg:h-[162px]";
const CARD_CAPTION =
  "absolute bottom-5 left-5 z-30 flex w-[260px] flex-col gap-1.5 text-white sm:w-[360px] lg:bottom-10 lg:left-10 lg:w-[520px] lg:gap-2";
const CARD_META =
  "absolute inset-x-5 top-[18px] z-30 flex items-center justify-between text-micro text-white lg:inset-x-10 lg:top-[33px]";
const INDICATOR_TRACK_PX = 160;
const INDICATOR_THUMB_PX = 32;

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

// The server and the hydration pass render the pinned stage; the gallery
// replaces it on the client only when Reduce Motion is set.
function usePrefersReducedMotion(): boolean {
  return useSyncExternalStore(subscribeReduced, reducedSnapshot, () => false);
}

// Screen x of the runway axis, in percent of the stage, for a picture that is
// `cover` times wider than the stage.
function screenX(pictureX: number, cover: number): string {
  return `${clamp(50 + (pictureX - 50) * cover, 8, 92).toFixed(2)}%`;
}

function Picture({
  event,
  index,
  sizes = "100vw",
  className,
}: {
  event: FashionEvent;
  index: number;
  sizes?: string;
  className?: string;
}) {
  const slug = eventSlug(event.name);
  const eager = index < EAGER_COUNT;
  return (
    // eslint-disable-next-line @next/next/no-img-element -- pre-sized WebP variants served as static files; the image optimizer is off on the live deploy
    <img
      src={`${ASSET_DIR}/${slug}-1280.webp`}
      srcSet={`${ASSET_DIR}/${slug}-1280.webp 1280w, ${ASSET_DIR}/${slug}.webp 2048w`}
      sizes={sizes}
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
  card,
}: {
  event: FashionEvent;
  today: string;
  textRef?: Ref<HTMLDivElement>;
  card?: boolean;
}) {
  return (
    <div
      ref={textRef}
      data-testid="fashion-caption"
      className={card ? CARD_CAPTION : CAPTION_BOX}
    >
      <h3
        className={
          card
            ? "text-[26px]/8 font-bold lg:text-[36px]/[42px]"
            : "text-title font-medium lg:text-title-lg"
        }
      >
        {event.name}
      </h3>
      <p
        className={`flex flex-wrap items-baseline gap-x-2 ${
          card
            ? "text-[14px]/[21px] text-white/90 lg:text-[18px]/7"
            : "text-body text-white/80"
        }`}
      >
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
  barRef: Ref<HTMLDivElement>;
}) {
  return (
    <div aria-hidden="true" data-testid="fashion-meta" className={META_ROW}>
      <div className="flex items-center gap-3">
        <span className="tabular-nums" data-testid="fashion-progress">
          {pad(position)} / {total}
        </span>
        <div
          data-testid="fashion-bar"
          className="h-px w-16 bg-white/25 lg:w-28"
        >
          <div
            ref={barRef}
            className="h-full origin-left scale-x-0 bg-white/80"
          />
        </div>
      </div>
      <span className="rounded-pill border border-white/30 px-2 py-0.5">
        Illustration
      </span>
    </div>
  );
}

function CardMeta({ position, total }: { position: number; total: number }) {
  return (
    <div data-testid="fashion-meta" className={CARD_META}>
      <div className="flex items-center gap-3">
        <span className="font-semibold tabular-nums">
          {pad(position)} / {total}
        </span>
        <div
          data-testid="fashion-card-bar"
          className="relative h-0.5 w-24 shrink-0 overflow-hidden rounded-[1px] bg-white/35"
        >
          <div
            className="h-full rounded-[1px] bg-white"
            style={{ width: `${((position / total) * 100).toFixed(2)}%` }}
          />
        </div>
      </div>
      <span className="rounded-pill bg-white/20 px-2.5 py-1">Illustration</span>
    </div>
  );
}

function Gallery({ events, today }: { events: FashionEvent[]; today: string }) {
  const thumbRef = useRef<HTMLDivElement>(null);

  const onScroll = (node: HTMLDivElement) => {
    const thumb = thumbRef.current;
    if (!thumb) return;
    const range = node.scrollWidth - node.clientWidth;
    const progress = range > 0 ? clamp(node.scrollLeft / range, 0, 1) : 0;
    thumb.style.transform = `translateX(${(
      progress *
      (INDICATOR_TRACK_PX - INDICATOR_THUMB_PX)
    ).toFixed(1)}px)`;
  };

  return (
    <div
      data-testid="fashion-gallery-frame"
      style={{ minHeight: STAGE_HEIGHT }}
      className="flex flex-col justify-center pb-12 pt-10 lg:pb-[88px] lg:pt-20"
    >
      <div
        role="region"
        aria-label="Fashion weeks gallery"
        tabIndex={0}
        data-testid="fashion-gallery"
        onScroll={(event) => onScroll(event.currentTarget)}
        className="snap-x snap-mandatory scroll-pl-4 overflow-x-auto overscroll-x-contain px-4 focus-visible:outline-2 focus-visible:-outline-offset-2 focus-visible:outline-brand-mark lg:scroll-pl-[120px] lg:px-[120px]"
      >
        <ul className="flex w-max gap-3 lg:gap-6">
          {events.map((event, index) => (
            <li
              key={event.name}
              data-testid="fashion-slide"
              className={CARD_BOX}
            >
              <Picture
                event={event}
                index={index}
                sizes="(min-width: 1024px) 960px, (min-width: 640px) 480px, 300px"
              />
              <div aria-hidden="true" className={CARD_SCRIM_BOTTOM} />
              <div aria-hidden="true" className={CARD_SCRIM_TOP} />
              <Caption event={event} today={today} card />
              <CardMeta position={index + 1} total={events.length} />
            </li>
          ))}
        </ul>
      </div>
      <div
        aria-hidden="true"
        data-testid="fashion-gallery-indicator"
        className="mt-6 h-1 w-[160px] self-start rounded-sm bg-border ml-4 lg:ml-[120px] lg:mt-8"
      >
        <div
          ref={thumbRef}
          data-testid="fashion-gallery-thumb"
          className="h-1 w-8 rounded-sm bg-brand-mark"
        />
      </div>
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
  const shadowRef = useRef<HTMLDivElement>(null);
  const barRef = useRef<HTMLDivElement>(null);
  const [active, setActive] = useState(0);
  const grade = walkerGrade(events[active]?.name ?? "");
  const anchors = events.map((event) => walkerAnchor(event.name));

  useEffect(() => {
    const track = trackRef.current;
    const stage = stageRef.current;
    const video = videoRef.current;
    if (!track || !stage) return;

    let frame = 0;
    let lastActive = 0;
    let wanted = 0;
    let pinTop = NAV_FALLBACK_PX;
    // A picture is object-cover: when the stage is narrower than 16:9 the
    // picture is wider than the stage and its axis moves out from the centre.
    let cover = 1;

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

      const pose = blendAnchors(t, anchors);
      stage.style.setProperty("--walker-x", screenX(pose.x, cover));
      if (shadowRef.current) {
        shadowRef.current.style.opacity = String(shadowOpacity(pose.floorLuma));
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
      const width = stage.offsetWidth;
      const height = stage.offsetHeight;
      cover =
        width > 0 && height > 0
          ? Math.max(1, (height * PICTURE_RATIO) / width)
          : 1;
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
    // eslint-disable-next-line react-hooks/exhaustive-deps -- anchors derive from the stable event list
  }, [total]);

  const first = anchors[0];

  return (
    <div
      ref={trackRef}
      data-testid="fashion-track"
      style={{ height: `calc(${total} * ${STAGE_HEIGHT})` }}
    >
      <div
        ref={stageRef}
        data-testid="fashion-stage"
        style={
          {
            height: STAGE_HEIGHT,
            "--walker-x": screenX(first.x, 1),
          } as CSSProperties
        }
        className={STAGE_BOX}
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
                className={`absolute inset-0 z-0 will-change-[opacity,transform] ${PICTURE_ORIGIN} ${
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
            ref={shadowRef}
            aria-hidden="true"
            data-testid="fashion-shadow"
            style={{ opacity: shadowOpacity(first.floorLuma) }}
            className={GROUND_SHADOW}
          >
            <div data-testid="fashion-shadow-soft" className={SHADOW_SOFT} />
            <div
              data-testid="fashion-shadow-contact"
              className={SHADOW_CONTACT}
            />
          </div>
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
