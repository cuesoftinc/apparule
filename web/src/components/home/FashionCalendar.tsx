"use client";

// Fashion Weeks and Runways (C46): a picture slideshow. The section pins and
// scrolling moves through one full-bleed empty-runway picture per event; only
// the event's name, city and dates sit on it, and the walking model's clip is
// scrubbed by the same scroll progress. The server renders both the pinned
// stage and the swipeable gallery and a prefers-reduced-motion media query
// picks one, so the first paint is already right; the walker's clip is only
// attached once the client confirms motion is allowed. Everything the scroll
// drives is a transform or an opacity, so the page never shifts. Rows, walker
// anchors, looks and legibility numbers come from data/fashion-events.ts and
// data/fashion-legibility.ts; every picture is a labelled illustration.
import { Space_Grotesk } from "next/font/google";
import {
  useEffect,
  useRef,
  useState,
  useSyncExternalStore,
  type CSSProperties,
  type Ref,
} from "react";
import { captionScrimStrength, scrimBreakpoint } from "@/data/caption-scrim";
import {
  blendAnchors,
  crossfadePair,
  dateLine,
  eventLocation,
  eventSlug,
  shadowOpacity,
  shadowShift,
  slideshowEvents,
  walkerAnchor,
  walkerGrade,
  walkerLook,
  type FashionEvent,
} from "@/data/fashion-events";
import {
  clamp,
  driftAt,
  pictureCover,
  screenPoint,
} from "@/data/stage-geometry";
import {
  CAPTION_PARALLAX_PX,
  CAPTION_ROOM_VAR,
  captionClearance,
  captionRoom,
} from "@/data/caption-clearance";
import {
  figureRect,
  pillLift,
  walkerXRange,
  type Rect,
} from "@/data/walker-clearance";
import { WALKER_SOLE_Y } from "@/data/walker-feet";
import { Container, SectionHeader } from "@/components/landing/parts";
import { clipHasAlpha } from "@/lib/clip-alpha";
import {
  CONTACT_FLOOR,
  REFLECTION_MAX,
  SHADOW_BOX,
  SHADOW_CONTACT_BOX,
  SHADOW_OCCLUSION_BOX,
  WALKER_H,
  WALKER_W,
  walkerCanvasSize,
  createSurface,
  feetAt,
  paintWalker,
  plantedAt,
  reflectionMask,
  soleAt,
  soleXAt,
  type WalkerSurface,
} from "./walker-paint";

const grotesk = Space_Grotesk({
  subsets: ["latin"],
  weight: "700",
  display: "swap",
});

const ASSET_DIR = "/landing/fashion-weeks";
// The walker's clip in the order it is tried: HEVC with alpha for the engines
// that decode its alpha plane (Safari), then VP9 with alpha for the rest. The
// browser skips a source whose type it cannot play; one it plays but decodes
// without alpha (HEVC in an engine that drops the plane) is found by reading
// the first drawn frame's corners, and the clip is dropped for the next.
const CLIPS = [
  { src: `${ASSET_DIR}/walker.mov`, type: 'video/quicktime; codecs="hvc1"' },
  { src: `${ASSET_DIR}/walker.webm`, type: "video/webm" },
] as const;
// Between repaint attempts while no frame of the clip has drawn her yet, and
// how many are made after a clip is attached before the poster is left standing.
const RETRY_MS = 100;
const RETRY_LIMIT = 400;
const REDUCE_QUERY = "(prefers-reduced-motion: reduce)";
// Slides within this many places of the active one hold a picture in the DOM.
const PICTURE_WINDOW = 2;
// Stage height and the sticky offset leave the landing nav (--landing-nav-h,
// 84 px, set by design/landing-tokens.css) in view.
const STAGE_HEIGHT = "calc(100svh - var(--landing-nav-h))";
// The track (spec C85 P7, decision 2): 30svh of scroll per event, plus 60svh.
const PER_EVENT = "30svh";
const TRACK_EXTRA = "60svh";
const NAV_FALLBACK_PX = 84;
const LG_PX = 1024;
// A caption is fully shown within 0.34 of a slide of its own and gone from
// 0.46, so the next one takes over after an 8% gap and two are never up together.
const TEXT_START = 0.46;
const TEXT_SPAN = 0.12;
// Across a cross-fade the outgoing picture pushes up to 3% further and the
// incoming one settles from 3% smaller (the drift itself is in
// data/stage-geometry.ts).
const PUSH = 0.03;
// The walker box is laid out with her soles on this line of the stage; each
// event's feet line moves her by transform from there.
const BASE_FEET = 88;
// Frames per second of the walker's clip.
const CLIP_FPS = 24;
// Sizes of a picture: the stage is cover-cropped 16:9, so when it is narrower
// than 16:9 the picture is as wide as the stage is tall times 16/9.
const STAGE_SIZES = "max(100vw, calc((100svh - 5.25rem) * 16 / 9))";
const GALLERY_SIZES =
  "(min-width: 1024px) 960px, (min-width: 640px) 480px, 300px";

// Layout spec: from lg the caption sits bottom left and the counter and the
// pill bottom right; on phones and tablets the counter sits top left, the pill
// top right and the caption at the bottom. Each slide carries a soft bottom
// scrim on its picture (under the walker, so it never veils her) and the
// counter and the pill sit on filled pills, so white text holds 4.5 to 1 on
// every event's picture (data/caption-scrim.ts, data/fashion-legibility.ts).
// On phones the date line keeps 44 px clear of the stage's bottom right corner
// (the 36 px Next dev badge sits there on `next dev`, plus 8 px), so it wraps
// rather than run under it.
const CAPTION_BOX =
  "absolute inset-x-5 bottom-5 z-30 flex flex-col gap-1.5 text-white min-[744px]:gap-2 lg:inset-x-auto lg:bottom-10 lg:left-12 lg:max-w-[min(600px,44vw,var(--cap-room,600px))]";
// The scrim is a gradient on a layer of its own (utility `caption-scrim`,
// generated from data/caption-scrim.ts): it holds full strength up to just
// above the caption (`--scrim-p`, px above the stage's floor edge), eases out
// over `--scrim-ramp` px (or to the stage's top) and, from lg, sideways
// between `--scrim-x0` and `--scrim-x1`. It runs 40 px below the stage's floor
// edge, so a caption riding up on the scroll never lifts its strong end off it.
const CAPTION_SCRIM =
  "pointer-events-none absolute inset-x-0 -bottom-10 z-10 h-[min(calc(var(--scrim-p)_+_var(--scrim-ramp)_+_40px),calc(100%_+_40px))] [--scrim-p:142px] [--scrim-ramp:560px] [--scrim-x0:99999px] [--scrim-x1:99999px] min-[744px]:[--scrim-p:152px] lg:[--scrim-p:240px] lg:[--scrim-x0:660px] lg:[--scrim-x1:1250px] caption-scrim";
const META_ROW =
  "absolute inset-x-5 top-5 z-30 flex items-center justify-between text-micro text-white lg:inset-x-auto lg:bottom-10 lg:right-12 lg:top-auto lg:justify-end lg:gap-4";
const METER_PILL =
  "flex items-center gap-3 rounded-pill bg-scrim/65 px-3 py-1.5";
const LABEL_PILL = "rounded-pill bg-scrim/65 px-2.5 py-1";
// Walker box is 9:16, centred on the runway axis of the active picture. The
// subject spans 88.5% of the clip and her soles sit at --sole (percent of the
// clip, from data/walker-feet.ts), so the box top and --walker-h put her soles
// at 88% of the stage and her height at 60% on phones and tablets and 68% from
// lg; the stage's --walker-x (percent of its width) and --feet-dy (percent of
// its height) move her by transform.
const WALKER_BOX =
  "pointer-events-none absolute left-0 top-[calc(88%_-_var(--walker-h)_*_var(--sole)_/_100)] z-20 aspect-[9/16] h-(--walker-h) [--walker-h:67.81%] will-change-transform lg:[--walker-h:76.84%]";
const WALKER_MOVE =
  "translate3d(calc(var(--walker-x) * 1cqw - 50% + var(--snap-x, 0px)), calc(var(--feet-dy) * 1cqh + var(--snap-y, 0px)), 0)";
const STAGE_BOX =
  "sticky top-(--landing-nav-h) isolate overflow-hidden bg-black [container-type:size]";
// The picture scales about her feet, so the floor under them never slides.
const PICTURE_BOX = "absolute inset-0 z-0 will-change-[opacity,transform]";
// Ground shadow centred on the sole line inside the walker box (sizes in
// walker-paint.ts): a wide soft ellipse, a tight contact ellipse that touches
// the soles and an ambient-occlusion ellipse that multiplies the floor right
// under the shoes, in a dark warm tint; the box opacity is scaled from the
// floor's luminance and the contact ellipse is firmest under the planted foot.
const GROUND_SHADOW =
  "pointer-events-none absolute left-1/2 -translate-x-1/2 -translate-y-1/2";
const SHADOW_SOFT =
  "absolute inset-0 rounded-[50%] bg-[radial-gradient(closest-side,rgb(14_8_4/0.8),transparent)] blur-[8px]";
const SHADOW_CONTACT =
  "absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 rounded-[50%] bg-[radial-gradient(closest-side,rgb(14_8_4/1),transparent)] blur-[2px]";
const SHADOW_OCCLUSION =
  "absolute left-1/2 top-1/2 -translate-x-1/2 -translate-y-1/2 rounded-[50%] bg-[radial-gradient(closest-side,rgb(6_3_2/1),transparent)] mix-blend-multiply blur-[1px]";
// Reflection: the clip's canvas mirrored about the sole line (the mirror
// follows her soles frame by frame), fading from the knees down so only a
// faint mirror of the legs shows on a glossy floor.
const REFLECTION_CANVAS =
  "pointer-events-none absolute inset-0 size-full opacity-0";
// Her poster frame is the only thing of hers painted until the canvas shows a
// frame of the clip, so she is on the runway before the clip loads. It is a CSS
// background inside the stage, which the reduced-motion media query hides, so
// Reduce Motion never fetches it. The video is a hidden frame source for the
// canvas: it is fully transparent, never display none or visibility hidden
// (WebKit on Linux presents no frame of a hidden video, so the canvas would
// draw nothing), so no browser can lay its own start-playback control over her
// (WebKit does that on a bare video while scripts are off); where no canvas can
// be had the poster stays and the video stays transparent.
const POSTER_LAYER =
  "pointer-events-none absolute inset-0 bg-contain bg-center bg-no-repeat";

// Reduce Motion gallery (Figma Gallery Desktop and Phone, Light and Dark):
// cards are 960x540 from lg and 300x460 on phones; the counter with its
// hairline bar sits top left, the Illustration pill top right and the caption
// bottom left at every width; the scroll-progress indicator sits under the
// carousel.
// `isolate` keeps the card's z-10 and z-30 layers inside the card, so a card
// scrolling under the sticky nav (z-10) never paints over it.
const CARD_BOX =
  "relative isolate h-[460px] w-[300px] shrink-0 snap-start overflow-hidden rounded-3xl bg-black sm:w-[480px] lg:h-[540px] lg:w-[960px]";
const CARD_SCRIM_BOTTOM =
  "pointer-events-none absolute inset-x-0 bottom-0 z-10 h-[230px] bg-gradient-to-b from-scrim/0 to-scrim opacity-72 lg:h-[297px]";
const CARD_SCRIM_TOP =
  "pointer-events-none absolute inset-x-0 top-0 z-10 h-[138px] bg-gradient-to-b from-scrim via-scrim via-45% to-scrim/0 opacity-70 lg:h-[162px]";
const CARD_CAPTION =
  "absolute bottom-5 left-5 z-30 flex w-[260px] flex-col gap-1.5 text-white sm:w-[360px] lg:bottom-10 lg:left-10 lg:w-[520px] lg:gap-2";
const CARD_META =
  "absolute inset-x-5 top-[18px] z-30 flex items-center justify-between text-micro text-white lg:inset-x-10 lg:top-[33px]";
const INDICATOR_TRACK_PX = 160;
const INDICATOR_THUMB_PX = 32;

function pad(value: number): string {
  return String(value).padStart(2, "0");
}

function subscribeReduced(onChange: () => void): () => void {
  if (typeof window.matchMedia !== "function") return () => {};
  const query = window.matchMedia(REDUCE_QUERY);
  query.addEventListener("change", onChange);
  return () => query.removeEventListener("change", onChange);
}

function motionAllowedSnapshot(): boolean {
  return (
    typeof window.matchMedia !== "function" ||
    !window.matchMedia(REDUCE_QUERY).matches
  );
}

// False on the server and during hydration, so nothing that costs bytes (the
// walker's clip) is attached until the client has confirmed motion is allowed.
function useMotionAllowed(): boolean {
  return useSyncExternalStore(
    subscribeReduced,
    motionAllowedSnapshot,
    () => false,
  );
}

function Picture({
  event,
  sizes,
  className,
}: {
  event: FashionEvent;
  sizes: string;
  className?: string;
}) {
  const slug = eventSlug(event.name);
  return (
    // eslint-disable-next-line @next/next/no-img-element -- pre-sized WebP variants served as static files; the image optimizer is off on the live deploy
    <img
      src={`${ASSET_DIR}/${slug}-1280.webp`}
      srcSet={`${ASSET_DIR}/${slug}-1280.webp 1280w, ${ASSET_DIR}/${slug}.webp 2048w`}
      sizes={sizes}
      width={1280}
      height={720}
      alt={`Illustration for ${event.name}`}
      loading="lazy"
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
  shown = true,
}: {
  event: FashionEvent;
  today: string;
  textRef?: Ref<HTMLDivElement>;
  card?: boolean;
  shown?: boolean;
}) {
  return (
    <div
      ref={textRef}
      data-testid="fashion-caption"
      className={`${card ? CARD_CAPTION : CAPTION_BOX}${shown ? "" : " opacity-0"}`}
    >
      <h3
        className={`${grotesk.className} font-bold text-balance ${
          card
            ? "text-[26px]/8 lg:text-[36px]/[42px]"
            : "caption-halo text-[26px]/8 min-[744px]:max-w-[520px] min-[744px]:text-[36px]/[42px] lg:max-w-none"
        }`}
      >
        {event.name}
      </h3>
      <p
        data-testid="fashion-dateline"
        className={`flex flex-wrap items-baseline gap-x-5 overflow-x-clip ${
          card
            ? "text-[14px]/[21px] text-white/90 lg:text-[18px]/7"
            : "caption-halo text-[14px]/[21px] text-white/[.88] max-[744px]:pr-11 min-[744px]:max-w-[520px] min-[744px]:text-[18px]/7 lg:max-w-none"
        }`}
      >
        <span>{eventLocation(event)}</span>
        <span className="relative before:absolute before:-left-3 before:text-white/50 before:content-['·']">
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
      <div data-testid="fashion-meter" className={METER_PILL}>
        <span className="tabular-nums" data-testid="fashion-progress">
          {pad(position)} / {total}
        </span>
        <div
          data-testid="fashion-bar"
          className="h-px w-16 bg-white/35 lg:w-28"
        >
          <div ref={barRef} className="h-full origin-left scale-x-0 bg-white" />
        </div>
      </div>
      <span data-testid="fashion-label" className={LABEL_PILL}>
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

// Hidden by the reduced-motion media query's absence: shown only when the
// user prefers reduced motion, so a person who does never sees the stage.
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
      className="hidden flex-col justify-center bg-ground pb-12 pt-10 motion-reduce:flex lg:pb-[88px] lg:pt-20"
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
              <Picture event={event} sizes={GALLERY_SIZES} />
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

function Pinned({
  events,
  today,
  motion,
}: {
  events: FashionEvent[];
  today: string;
  motion: boolean;
}) {
  const total = events.length;
  const trackRef = useRef<HTMLDivElement>(null);
  const stageRef = useRef<HTMLDivElement>(null);
  const pictureRefs = useRef<(HTMLDivElement | null)[]>([]);
  const textRefs = useRef<(HTMLDivElement | null)[]>([]);
  const scrimRefs = useRef<(HTMLDivElement | null)[]>([]);
  const videoRef = useRef<HTMLVideoElement>(null);
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const reflectionRef = useRef<HTMLCanvasElement>(null);
  const walkerRef = useRef<HTMLDivElement>(null);
  const shadowRef = useRef<HTMLDivElement>(null);
  const occlusionRef = useRef<HTMLDivElement>(null);
  const contactRef = useRef<HTMLDivElement>(null);
  const softRef = useRef<HTMLDivElement>(null);
  const posterRef = useRef<HTMLDivElement>(null);
  const barRef = useRef<HTMLDivElement>(null);
  const [active, setActive] = useState(0);
  const [skipped, setSkipped] = useState(0);
  const grade = walkerGrade(events[active]?.name ?? "");
  const anchors = events.map((event) => walkerAnchor(event.name));

  // The clip is only fetched once motion is confirmed; a clip dropped for lacking alpha loads the next.
  useEffect(() => {
    const video = videoRef.current;
    if (!video || !motion) return;
    video.preload = "auto";
    video.load();
  }, [motion, skipped]);

  useEffect(() => {
    const track = trackRef.current;
    const stage = stageRef.current;
    const video = videoRef.current;
    if (!motion || !track || !stage) return;

    const looks = events.map((event) => walkerLook(event.name));
    let frame = 0;
    let lastActive = 0;
    let wanted = 0;
    let pinTop = NAV_FALLBACK_PX;
    // Where she stands in each picture, in percent of the stage: a picture is
    // object-cover, so when the stage is narrower (wider) than 16:9 the
    // picture is wider (taller) than the stage and its axis (feet line) moves
    // out from the centre; on phones and tablets the feet also stay clear of
    // the caption.
    let poses = anchors;
    let surface: WalkerSurface | null = null;
    let canvasLive = false;
    let canvasBroken = false;
    let lastDrawn = false;
    let stopped = false;
    let retryTimer = 0;
    let retries = 0;
    let frameWatch = false;
    let pair = crossfadePair(0, total);
    // Walker box size in px, to turn the clip's foot positions into transforms.
    let boxW = 0;
    let boxH = 0;
    // The stage's progress and label pills, in px from the stage's top left.
    let pills: Rect[] = [];
    // Canvas pixels under one screen pixel: one grain cell of the film grain.
    let grainCell = 1;

    const seek = () => {
      if (!video || !Number.isFinite(video.duration)) return;
      if (Math.abs(video.currentTime - wanted) > 0.02) {
        video.currentTime = wanted;
      }
    };

    const paint = () => {
      const canvas = canvasRef.current;
      if (!video || !canvas || canvasBroken) return;
      surface ??= createSurface(canvas, reflectionRef.current);
      if (!surface) {
        // No canvas: her poster frame stays; the bare clip is never shown.
        canvasBroken = true;
        return;
      }
      const result = paintWalker(
        surface,
        video,
        looks[pair.from],
        looks[pair.to],
        pair.weight,
        canvas.width,
        canvas.height,
        {
          cell: grainCell,
          frame: Math.round(video.currentTime * CLIP_FPS),
          wide: scrimBreakpoint(stage.offsetWidth) === "desktop",
        },
      );
      lastDrawn = result.drawn;
      if (result.drawn && !canvasLive) {
        // A frame decoded without alpha would lay a slab over the runway: drop the HEVC clip for the next one.
        if (
          /\.mov(\?|$)/.test(video.currentSrc) &&
          !clipHasAlpha(surface.main, canvas.width, canvas.height)
        ) {
          retries = 0;
          setSkipped((count) => Math.max(count, 1));
          return;
        }
        canvasLive = true;
        canvas.style.opacity = "1";
        if (posterRef.current) posterRef.current.style.opacity = "0";
      }
      if (reflectionRef.current) {
        reflectionRef.current.style.opacity = String(
          canvasLive ? (result.gloss * REFLECTION_MAX).toFixed(3) : 0,
        );
      }
      if (canvasLive && !lastDrawn) watch();
    };

    // Until a frame has drawn her the canvas keeps trying, and again after any
    // draw that comes out empty: a browser presents the frame of a paused clip
    // after its events, so the draw is repeated on every presented frame (where
    // the browser reports them) and on a timer.
    const settled = () => stopped || canvasBroken || (canvasLive && lastDrawn);
    const retry = () => {
      retryTimer = 0;
      if (settled()) return;
      paint();
      watch();
    };
    const watch = () => {
      if (settled() || !video) return;
      if (!retryTimer && retries < RETRY_LIMIT) {
        retries += 1;
        retryTimer = window.setTimeout(retry, RETRY_MS);
      }
      if (!frameWatch && "requestVideoFrameCallback" in video) {
        frameWatch = true;
        video.requestVideoFrameCallback(() => {
          frameWatch = false;
          if (settled()) return;
          paint();
          watch();
        });
      }
    };
    const restart = () => {
      retries = 0;
      schedule();
      watch();
    };

    // Her box lands on whole device pixels, so the canvas is drawn 1:1 and the
    // browser never resamples her (a half-pixel shift halves the film grain).
    const snapWalker = (): DOMRect | null => {
      const walker = walkerRef.current;
      if (!walker) return null;
      stage.style.setProperty("--snap-x", "0px");
      stage.style.setProperty("--snap-y", "0px");
      const rect = walker.getBoundingClientRect();
      const dpr = window.devicePixelRatio || 1;
      stage.style.setProperty(
        "--snap-x",
        `${(Math.round(rect.left * dpr) / dpr - rect.left).toFixed(3)}px`,
      );
      stage.style.setProperty(
        "--snap-y",
        `${(Math.round(rect.top * dpr) / dpr - rect.top).toFixed(3)}px`,
      );
      return rect;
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
      pair = crossfadePair(t, total);

      for (let i = 0; i < total; i++) {
        const d = t - i;
        const distance = Math.abs(d);
        const picture = pictureRefs.current[i];
        const text = textRefs.current[i];
        if (picture) {
          // The outgoing picture holds until the incoming one has covered it,
          // so two venues never sit at half strength together.
          let opacity = 0;
          let push = 1;
          if (pair.from === pair.to) opacity = 1;
          else if (i === pair.from) {
            opacity = pair.weight >= 1 ? 0 : 1;
            push = 1 + PUSH * pair.weight;
          } else if (i === pair.to) {
            opacity = pair.weight;
            push = 1 - PUSH + PUSH * pair.weight;
          }
          picture.style.opacity = String(opacity);
          if (opacity > 0) {
            picture.style.transform = `scale(${(driftAt(d) * push).toFixed(4)})`;
          }
        }
        const scrim = scrimRefs.current[i];
        if (scrim) {
          // The scrim is part of the picture: it cross-fades with the pair
          // (never two at once beyond the hand-over) and rides with its text.
          let strength = 0;
          if (pair.from === pair.to) strength = i === pair.from ? 1 : 0;
          else if (i === pair.from) strength = 1 - pair.weight;
          else if (i === pair.to) strength = pair.weight;
          scrim.style.opacity = String(strength);
          scrim.style.transform = `translate3d(0, ${(-d * CAPTION_PARALLAX_PX).toFixed(1)}px, 0)`;
        }
        if (text) {
          const opacity = clamp((TEXT_START - distance) / TEXT_SPAN, 0, 1);
          text.style.opacity = String(opacity);
          text.style.transform = `translate3d(0, ${(-d * CAPTION_PARALLAX_PX).toFixed(1)}px, 0)`;
        }
      }

      const pose = blendAnchors(t, poses);
      stage.style.setProperty("--walker-x", pose.x.toFixed(2));
      stage.style.setProperty("--feet-dy", (pose.feetY - BASE_FEET).toFixed(2));
      const placed = snapWalker();
      if (placed && pills.length > 0) {
        // her figure keeps its gap from the progress and label pills: where she would stand nearer, she stands higher
        const origin = stage.getBoundingClientRect();
        const lift = pillLift(
          figureRect({
            left: placed.left - origin.left,
            top: placed.top - origin.top,
            right: placed.right - origin.left,
            bottom: placed.bottom - origin.top,
          }),
          pills,
        );
        if (lift > 0) {
          stage.style.setProperty(
            "--feet-dy",
            (pose.feetY - BASE_FEET - (lift / origin.height) * 100).toFixed(3),
          );
          snapWalker();
        }
      }
      const frac = t % 1;
      const feet = feetAt(frac);
      // Every ground layer rides her soles: dy is how far the sole line is from
      // its mean, in px of the walker box, and the contact ellipse sits under the lowest sole.
      const dy = ((soleAt(frac) - WALKER_SOLE_Y) * boxH) / 100;
      const lowDx = (((soleXAt(frac) - feet.x) * boxW) / 100).toFixed(1);
      if (shadowRef.current) {
        shadowRef.current.style.opacity = String(shadowOpacity(pose.floorLuma));
        const dx = ((feet.x - 50) * boxW) / 100;
        shadowRef.current.style.transform = `translate3d(${dx.toFixed(1)}px, ${dy.toFixed(1)}px, 0)`;
        // The key light of the venue (blended across a cross-fade) drops the
        // soft shadow to the side away from it; the contact ellipse follows a
        // third of the way, as it stays under her soles.
        const slide =
          (shadowShift(looks[pair.from].light) * (1 - pair.weight) +
            shadowShift(looks[pair.to].light) * pair.weight) *
          ((SHADOW_BOX.w * boxW) / 100);
        if (softRef.current) {
          softRef.current.style.transform = `translate3d(${slide.toFixed(1)}px, 0, 0)`;
        }
        if (occlusionRef.current) {
          occlusionRef.current.style.transform = `translate3d(${lowDx}px, 0, 0)`;
        }
        if (contactRef.current) {
          contactRef.current.style.transform = `translate3d(${(Number(lowDx) + slide / 3).toFixed(1)}px, 0, 0)`;
          contactRef.current.style.opacity = (
            CONTACT_FLOOR +
            (1 - CONTACT_FLOOR) * plantedAt(frac)
          ).toFixed(3);
        }
      }
      if (reflectionRef.current) {
        reflectionRef.current.style.transform = `translate3d(0, ${(2 * dy).toFixed(1)}px, 0) scaleY(-1)`;
      }

      if (video && Number.isFinite(video.duration)) {
        wanted = (t % 1) * video.duration;
        if (!video.seeking) seek();
      }
      paint();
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
      boxW = walkerRef.current?.offsetWidth ?? 0;
      boxH = walkerRef.current?.offsetHeight ?? 0;
      const dpr = window.devicePixelRatio || 1;
      const canvas = canvasRef.current;
      if (canvas && boxW > 0 && boxH > 0) {
        const size = walkerCanvasSize(boxW, boxH, dpr);
        for (const layer of [canvas, reflectionRef.current]) {
          if (
            layer &&
            (layer.width !== size.width || layer.height !== size.height)
          ) {
            layer.width = size.width;
            layer.height = size.height;
          }
        }
      }
      grainCell = clamp(
        (canvas?.height ?? WALKER_H) / Math.max(1, boxH * dpr),
        1,
        8,
      );
      const width = stage.offsetWidth;
      const height = stage.offsetHeight;
      const sized = width > 0 && height > 0;
      const { x: coverX, y: coverY } = pictureCover(width, height);
      const clearCaption = sized && width < LG_PX;
      const origin = stage.getBoundingClientRect();
      pills = [
        ...stage.querySelectorAll(
          '[data-testid="fashion-meter"], [data-testid="fashion-label"]',
        ),
      ].map((pill) => {
        const r = pill.getBoundingClientRect();
        return {
          left: r.left - origin.left,
          top: r.top - origin.top,
          right: r.right - origin.left,
          bottom: r.bottom - origin.top,
        };
      });
      // her figure stays inside the stage's sides at every blend of two poses
      const reach = sized && boxW > 0 ? walkerXRange(width, boxW) : null;
      poses = anchors.map((anchor, index) => {
        const picked = screenPoint(anchor.x, coverX, 8, 92);
        const x = reach ? clamp(picked, reach.min, reach.max) : picked;
        const feet = screenPoint(anchor.feetY, coverY, 4, 96);
        let y = feet;
        const text = textRefs.current[index];
        if (text && sized) {
          if (clearCaption) {
            // below lg the caption sits under her: her lowest sole of the loop stays a gap above it
            text.style.removeProperty(CAPTION_ROOM_VAR);
            if (text.offsetHeight > 0) {
              y = Math.min(
                y,
                ((text.offsetTop - captionClearance(boxH)) / height) * 100,
              );
            }
          } else {
            // from lg it sits left of her: it takes the room left of her figure, a gap short of it
            text.style.setProperty(
              CAPTION_ROOM_VAR,
              `${Math.max(0, captionRoom((x / 100) * width, boxW, text.offsetLeft))}px`,
            );
          }
        }
        const picture = pictureRefs.current[index];
        if (picture) picture.style.transformOrigin = `${picked}% ${feet}%`;
        return { ...anchor, x, feetY: y };
      });
      schedule();
    };

    measure();
    window.addEventListener("scroll", schedule, { passive: true });
    window.addEventListener("resize", measure);
    video?.addEventListener("loadedmetadata", schedule);
    video?.addEventListener("loadeddata", restart);
    video?.addEventListener("canplay", restart);
    video?.addEventListener("seeked", seek);
    video?.addEventListener("seeked", paint);
    void document.fonts?.ready.then(measure);
    watch();
    return () => {
      stopped = true;
      if (retryTimer) window.clearTimeout(retryTimer);
      if (frame) cancelAnimationFrame(frame);
      window.removeEventListener("scroll", schedule);
      window.removeEventListener("resize", measure);
      video?.removeEventListener("loadedmetadata", schedule);
      video?.removeEventListener("loadeddata", restart);
      video?.removeEventListener("canplay", restart);
      video?.removeEventListener("seeked", seek);
      video?.removeEventListener("seeked", paint);
    };
    // eslint-disable-next-line react-hooks/exhaustive-deps -- anchors derive from the stable event list
  }, [total, motion]);

  const first = anchors[0];

  return (
    <div
      ref={trackRef}
      data-testid="fashion-track"
      data-track="fashion-weeks"
      style={{ height: `calc(${total} * ${PER_EVENT} + ${TRACK_EXTRA})` }}
      className="motion-reduce:hidden"
    >
      <div
        ref={stageRef}
        data-testid="fashion-stage"
        style={
          {
            height: STAGE_HEIGHT,
            "--walker-x": first.x.toFixed(2),
            "--feet-dy": (first.feetY - BASE_FEET).toFixed(2),
          } as CSSProperties
        }
        className={STAGE_BOX}
      >
        <ol className="absolute inset-0 m-0 list-none p-0">
          {events.map((event, index) => (
            <li
              key={event.name}
              data-testid="fashion-slide"
              data-fw-event=""
              className="absolute inset-0"
            >
              <div
                data-testid="fashion-picture"
                ref={(node) => {
                  pictureRefs.current[index] = node;
                }}
                style={{
                  transformOrigin: `${anchors[index].x}% ${anchors[index].feetY}%`,
                }}
                className={`${PICTURE_BOX} ${
                  Math.abs(index - active) > PICTURE_WINDOW ? "hidden" : ""
                } ${index === 0 ? "opacity-100" : "opacity-0"}`}
              >
                <Picture event={event} sizes={STAGE_SIZES} />
              </div>
              <div
                ref={(node) => {
                  scrimRefs.current[index] = node;
                }}
                aria-hidden="true"
                data-testid="fashion-scrim"
                style={
                  {
                    "--scrim-a": captionScrimStrength(eventSlug(event.name)),
                  } as CSSProperties
                }
                className={`${CAPTION_SCRIM}${index === 0 ? "" : " opacity-0"}`}
              />
              <Caption
                event={event}
                today={today}
                shown={index === 0}
                textRef={(node) => {
                  textRefs.current[index] = node;
                }}
              />
            </li>
          ))}
        </ol>
        <div
          ref={walkerRef}
          data-testid="fashion-walker"
          style={
            {
              transform: WALKER_MOVE,
              "--sole": WALKER_SOLE_Y,
            } as CSSProperties
          }
          className={WALKER_BOX}
        >
          <div
            ref={posterRef}
            aria-hidden="true"
            data-testid="fashion-walker-poster"
            style={{
              filter: grade,
              backgroundImage: `url(${ASSET_DIR}/walker-poster.webp)`,
            }}
            className={POSTER_LAYER}
          />
          <div
            ref={shadowRef}
            aria-hidden="true"
            data-testid="fashion-shadow"
            style={{
              opacity: shadowOpacity(first.floorLuma),
              top: `${WALKER_SOLE_Y}%`,
              width: `${SHADOW_BOX.w}%`,
              height: `${SHADOW_BOX.h}%`,
            }}
            className={GROUND_SHADOW}
          >
            <div
              ref={softRef}
              data-testid="fashion-shadow-soft"
              className={SHADOW_SOFT}
            />
            <div
              ref={contactRef}
              data-testid="fashion-shadow-contact"
              style={{
                width: `${SHADOW_CONTACT_BOX.w}%`,
                height: `${SHADOW_CONTACT_BOX.h}%`,
              }}
              className={SHADOW_CONTACT}
            />
            <div
              ref={occlusionRef}
              data-testid="fashion-shadow-occlusion"
              style={{
                width: `${SHADOW_OCCLUSION_BOX.w}%`,
                height: `${SHADOW_OCCLUSION_BOX.h}%`,
              }}
              className={SHADOW_OCCLUSION}
            />
          </div>
          <canvas
            ref={reflectionRef}
            aria-hidden="true"
            data-testid="fashion-reflection"
            width={WALKER_W}
            height={WALKER_H}
            style={{
              filter: grade,
              transformOrigin: `50% ${WALKER_SOLE_Y}%`,
              transform: "scaleY(-1)",
              maskImage: reflectionMask(),
              WebkitMaskImage: reflectionMask(),
            }}
            className={REFLECTION_CANVAS}
          />
          <video
            ref={videoRef}
            aria-hidden="true"
            tabIndex={-1}
            muted
            playsInline
            preload="none"
            poster={motion ? `${ASSET_DIR}/walker-poster.webp` : undefined}
            controlsList="nodownload nofullscreen noremoteplayback"
            disablePictureInPicture
            disableRemotePlayback
            data-grade={grade}
            style={{ filter: grade }}
            className="no-native-controls opacity-0 pointer-events-none relative size-full object-contain"
          >
            {motion ? (
              <>
                {CLIPS.slice(skipped).map((clip) => (
                  <source key={clip.src} src={clip.src} type={clip.type} />
                ))}
              </>
            ) : null}
          </video>
          <canvas
            ref={canvasRef}
            aria-hidden="true"
            data-testid="fashion-walker-canvas"
            width={WALKER_W}
            height={WALKER_H}
            style={{ filter: grade }}
            className="pointer-events-none absolute inset-0 size-full opacity-0"
          />
        </div>
        <Meta position={active + 1} total={total} barRef={barRef} />
      </div>
    </div>
  );
}

export function FashionCalendar({ today }: { today: string }) {
  const events = slideshowEvents(today);
  const motion = useMotionAllowed();

  return (
    <section
      id="fashion-weeks"
      aria-labelledby="fashion-weeks-heading"
      data-section=""
      className="relative w-full scroll-mt-(--landing-nav-h) bg-ln-ground pt-(--ln-section-y)"
    >
      {/* spec C85 P7: the heading is visible, pattern A with no eyebrow, the
          section padding above it and the header gap down to the stage */}
      <Container className="mb-(--ln-header-gap)">
        <SectionHeader
          title="Fashion Weeks and Runways"
          titleId="fashion-weeks-heading"
          pattern="centred"
        />
      </Container>
      <Pinned events={events} today={today} motion={motion} />
      <Gallery events={events} today={today} />
    </section>
  );
}
