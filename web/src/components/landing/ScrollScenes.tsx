"use client";

import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { webglAvailable } from "@/components/body-viewer/webgl";
import { SCENES, SECTION_COPY, type Scene } from "./landing-content";
import { ty } from "./landing-type";
import { Reveal } from "./motion/Reveal";
import {
  prefersReducedMotion,
  slowConnection,
  supportsMotion,
  watchReducedMotion,
} from "./motion/env";
import { Section, SectionHeader } from "./parts";
import { RunwayScrub } from "./RunwayScrub";
import { RUNWAY_SCENE_CLIP } from "./runway-clips";
import { registerSurface } from "./scenes/sceneManager";
import type { SceneId } from "./scenes/scene-math";

// See It First (Figma "Stage · …" frames, C85 P5, C88): three scenes, each a
// scroll track with a sticky stage under the nav. The stage is the site's own
// card (raised fill, hairline border, the card radius, 24 px inside on
// tablets and up) holding a framed picture slot (16 px radius, the page
// ground inside) and the text beside it (C88), or under it on phones. Under
// the live canvas a poster always holds the picture. The server HTML shows
// the finished poster; when the scene can run, the client swaps in the start
// poster only while the stage is more than one viewport away, and the canvas
// fades in over the poster after its first frame. Reduce Motion, no WebGL, a
// slow connection or no first frame 2.5 s after the stage is reached leave
// the finished poster, with no canvas. The runway scene has no canvas: its slot
// holds the Runway Walk clip's first frame and a video the scroll scrubs
// (RunwayScrub), under the same first-frame rules.

/**
 * The stage geometry, as custom properties on each track (% is the
 * block's width wherever a track's margin reads it, which is the card's width;
 * --sc-stage is on the block):
 * --sc-stage the stage, one screen under the nav;
 * --sc-pad the card's padding, --sc-frac the slot's share of the card's inside
 * (1 on phones, a half to 1179, 58% from 1180, as Figma's 668 of 1152);
 * --sc-aspect the slot's shape: the band's poster shape (361 × 451, 464 × 580,
 * 690 × 740), or the runway clip's 9:16;
 * --sc-hmax the tallest the slot may be: clamp(240, stage - 312, 451) on
 * phones, the stage less 12 px above and below and the card's padding and
 * border from 744;
 * --sc-slotw and --sc-h the slot's width and height (the track is a size
 * container, so 100cqw is the card's width wherever the stage reads it);
 * --sc-card the card's height from 744.
 * The stage is the card's own height: no ground above or below it in the page,
 * so the section lead sits one header gap above the first card and the cards
 * one block gap apart. Pinned, it sits centred under the nav from 744 (12 px
 * under it on phones) while the track's 70svh of scrub passes.
 */
export const SCENES_BLOCK_CLASS =
  "flex flex-col [--sc-stage:calc(100svh_-_var(--landing-nav-h))]";
export const SCENE_VARS = [
  "[--sc-pad:16px] [--sc-frac:1] [--sc-hmax:min(451px,max(240px,calc(var(--sc-stage)_-_312px)))]",
  "[--sc-slotw:min(calc((100cqw_-_2_*_var(--sc-pad)_-_2px)_*_var(--sc-frac)),calc(var(--sc-hmax)_*_var(--sc-aspect)))]",
  "[--sc-h:calc(var(--sc-slotw)_/_var(--sc-aspect))]",
  "[--sc-card:calc(var(--sc-h)_+_2_*_var(--sc-pad)_+_2px)]",
  "min-[744px]:[--sc-pad:24px] min-[744px]:[--sc-frac:0.5] min-[744px]:[--sc-hmax:calc(var(--sc-stage)_-_74px)]",
  "min-[1180px]:[--sc-frac:0.58]",
].join(" ");
/** The poster scenes keep their band's poster shape: 722 × 902, 928 × 1160, 1380 × 1480. */
export const SCENE_ASPECT_POSTER =
  "[--sc-aspect:0.800443] min-[744px]:[--sc-aspect:0.8] min-[1180px]:[--sc-aspect:0.932432]";
/** The runway video is the clip's own 9:16 at every width. */
export const SCENE_ASPECT_VIDEO =
  "[--sc-aspect:0.5625] min-[744px]:[--sc-aspect:0.5625] min-[1180px]:[--sc-aspect:0.5625]";
/** The first track starts one header gap under the section lead, the others one block gap under the card before. */
export const SCENE_TRACK_FIRST = "mt-(--ln-header-gap)";
export const SCENE_TRACK_NEXT = "mt-(--ln-block-gap)";
/** The track's whole class: its height, its geometry, its margins. */
export function sceneTrackClass(id: SceneId, index: number): string {
  return clsx(
    SCENE_TRACK_CLASS,
    SCENE_VARS,
    "[container-type:inline-size]",
    id === "runway" ? SCENE_ASPECT_VIDEO : SCENE_ASPECT_POSTER,
    index === 0 ? SCENE_TRACK_FIRST : SCENE_TRACK_NEXT,
  );
}
/** The track: the stage, then 70svh of scrub (a spacer after it), so a scene scrolls through at the page's own pace; under Reduce Motion the spacer is gone and the track is the stage. */
export const SCENE_TRACK_CLASS = "relative";
/** The scrub's length: the stage's travel while it is pinned. */
export const SCENE_SCRUB_CLASS = "motion-safe:h-[70svh]";
/** The stage: the card's own height, sticky under the nav (centred in the screen from 744, 12 px under the nav on phones); static under Reduce Motion. */
export const SCENE_STAGE_CLASS =
  "sticky top-[calc(var(--landing-nav-h)_+_12px)] min-[744px]:top-[calc(var(--landing-nav-h)_+_max(12px,(var(--sc-stage)_-_var(--sc-card))_/_2))] motion-reduce:static";
/** The card, as Figma's Stage frame: raised fill, hairline border, card radius; the slot and the text in a row from 744, in a column on phones. */
export const SCENE_GRID_CLASS =
  "flex min-w-0 flex-col gap-5 overflow-hidden rounded-(--ln-radius-card) border border-ln-line bg-ln-raised p-(--sc-pad) min-[744px]:flex-row min-[744px]:items-center min-[744px]:gap-8 min-[1180px]:gap-12";
/** Scene 2 puts the slot on the right from 744. */
export const SCENE_GRID_FLIP = "min-[744px]:flex-row-reverse";
/** The slot's holder: its share of the card, no taller than --sc-hmax, centred on phones. */
export const SCENE_SPAN_CLASS =
  "mx-auto w-[min(calc(100%_*_var(--sc-frac)),calc(var(--sc-hmax)_*_var(--sc-aspect)))] min-w-0 shrink-0 min-[744px]:mx-0";
/** The picture slot: the band's poster shape, its corners rounded as the site's pictures, the page ground inside. */
export const SCENE_CANVAS_CLASS =
  "relative aspect-(--sc-aspect) w-full overflow-hidden rounded-2xl bg-ln-ground";
/** The text: under the slot below 744; beside it from 744, centred on it, taking the rest of the card. */
export const SCENE_TEXT_CLASS = "flex min-w-0 flex-col min-[744px]:flex-1";
/** The chapter title: balanced lines. */
export const SCENE_TITLE_CLASS = "text-balance";
/** The sentence: no word left alone on its last line. */
export const SCENE_LEAD_CLASS = "mt-(--ln-title-gap) text-pretty";

const FADE =
  "transition-opacity duration-300 ease-standard motion-reduce:transition-none";
const FILL = "absolute inset-0 block size-full object-cover";

// ---- posters (A3) -----------------------------------------------------------

export const POSTER_THEMES = ["light", "dark"] as const;
export const POSTER_FRAMES = ["start", "end"] as const;
/** Each band's poster: twice the band's canvas box at its design width, in the canvas box's shape. */
export const POSTER_BANDS = {
  desktop: { media: "(min-width: 1180px)", width: 1380, height: 1480 },
  tablet: { media: "(min-width: 744px)", width: 928, height: 1160 },
  phone: { media: null, width: 722, height: 902 },
} as const;
export type PosterBand = keyof typeof POSTER_BANDS;
export type PosterFrame = (typeof POSTER_FRAMES)[number];
export type PosterTheme = (typeof POSTER_THEMES)[number];

export function posterFile(
  id: SceneId,
  frame: PosterFrame,
  theme: PosterTheme,
  band: PosterBand,
): string {
  return `/landing/scenes/${id}-${frame}-${theme}-${band}.avif`;
}

/** One frame's poster in both themes; CSS shows the page theme's, and the hidden one is never fetched. */
function Poster({
  id,
  frame,
  className,
}: {
  id: SceneId;
  frame: PosterFrame;
  className?: string;
}) {
  return POSTER_THEMES.map((theme) => (
    <picture key={theme} data-ln-theme={theme}>
      <source
        media={POSTER_BANDS.desktop.media}
        srcSet={posterFile(id, frame, theme, "desktop")}
      />
      <source
        media={POSTER_BANDS.tablet.media}
        srcSet={posterFile(id, frame, theme, "tablet")}
      />
      <img
        src={posterFile(id, frame, theme, "phone")}
        width={POSTER_BANDS.phone.width}
        height={POSTER_BANDS.phone.height}
        alt=""
        loading="lazy"
        decoding="async"
        draggable={false}
        data-scene-poster={frame}
        className={clsx(FILL, className)}
      />
    </picture>
  ));
}

// ---- one scene ----------------------------------------------------------------

/** No first frame this long after the stage is reached: the finished poster stays. */
export const FIRST_FRAME_MS = 2500;
/** The runway video is fetched whole first: it gets longer; a late frame still shows over the poster. */
export const VIDEO_FIRST_FRAME_MS = 8000;

let canDraw: boolean | null = null;
/** The scene may run: no Reduce Motion, the connection is not slow and (for a canvas) WebGL works (the tests' "off" mode stills only the entrances). */
function mayRun(needsGl: boolean): boolean {
  if (!supportsMotion() || prefersReducedMotion() || slowConnection())
    return false;
  if (!needsGl) return true;
  canDraw ??= webglAvailable();
  return canDraw;
}

/** "still": the finished poster alone. "waiting": the canvas is loading over its poster. "drawn": the canvas shows. "fallback": no first frame, back to the finished poster. */
type Phase = "still" | "waiting" | "drawn" | "fallback";

/** Off this far from the screen (a viewport above and below), the poster may change. */
const FAR_MARGIN = "100% 0px 100% 0px";

function SceneStage({
  scene,
  flip,
  index,
}: {
  scene: Scene;
  flip: boolean;
  index: number;
}) {
  const isVideo = scene.id === "runway";
  const track = useRef<HTMLElement>(null);
  const stage = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const video = useRef<{ onFrame(): void; onFail(): void } | null>(null);
  const [live, setLive] = useState(false);
  const [phase, setPhase] = useState<Phase>("still");
  // the runway file could not be fetched or played: the poster stays for good
  const [broken, setBroken] = useState(false);
  // the server's finished poster stays until the stage is a viewport away
  const [poster, setPoster] = useState<PosterFrame>("end");

  useEffect(() => {
    const decide = () => setLive(mayRun(!isVideo));
    decide();
    return watchReducedMotion(decide);
  }, [isVideo]);

  // While the stage is more than one viewport away, its poster is the frame
  // the visitor will meet: the start below the screen, the finished one above.
  // Within a viewport it never changes, so a poster never rewinds on screen.
  useEffect(() => {
    const stageEl = stage.current;
    if (!live || !stageEl || isVideo) return;
    const far = new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting) return;
        setPoster(entry.boundingClientRect.top > 0 ? "start" : "end");
      },
      { rootMargin: FAR_MARGIN },
    );
    far.observe(stageEl);
    return () => far.disconnect();
  }, [live, isVideo]);

  useEffect(() => {
    const trackEl = track.current;
    const stageEl = stage.current;
    const canvasEl = canvas.current;
    if (!live || !trackEl || !stageEl || (!isVideo && !canvasEl)) {
      setPhase("still");
      return;
    }
    setPhase("waiting");
    let drawn = false;
    let timer = 0;
    let release = () => {};
    const clock = isVideo ? VIDEO_FIRST_FRAME_MS : FIRST_FRAME_MS;
    const fail = () => {
      if (drawn) return;
      window.clearTimeout(timer);
      seen.disconnect();
      release();
      release = () => {};
      setPhase("fallback");
    };
    const frame = () => {
      if (drawn) return;
      drawn = true;
      window.clearTimeout(timer);
      seen.disconnect();
      setPhase("drawn");
    };
    // the first-frame clock runs only while the stage is on screen
    const seen = new IntersectionObserver(([entry]) => {
      if (drawn) return;
      window.clearTimeout(timer);
      timer = entry.isIntersecting ? window.setTimeout(fail, clock) : 0;
    });
    seen.observe(stageEl);
    if (isVideo) {
      // a late first frame still shows: the poster stands in only while it is missing
      video.current = {
        onFrame: frame,
        onFail: () => {
          fail();
          setBroken(true);
        },
      };
      return () => {
        video.current = null;
        window.clearTimeout(timer);
        seen.disconnect();
      };
    }
    if (!canvasEl) return;
    release = registerSurface({
      id: scene.id,
      track: trackEl,
      stage: stageEl,
      canvas: canvasEl,
      onStatus: (status) => {
        if (status === "unavailable") fail();
      },
      onFrame: frame,
    });
    return () => {
      window.clearTimeout(timer);
      seen.disconnect();
      release();
    };
  }, [live, scene.id, isVideo]);

  const running = live && phase !== "still";
  const shown: PosterFrame =
    running && poster === "start" && phase !== "fallback" ? "start" : "end";
  return (
    <section
      ref={track}
      data-scene={scene.id}
      data-track={`scene-${scene.id}`}
      aria-label={scene.title}
      className={sceneTrackClass(scene.id, index)}
    >
      <div
        ref={stage}
        data-stage={`scene-${scene.id}`}
        data-phase={phase}
        className={SCENE_STAGE_CLASS}
      >
        <div
          data-grid={`scene-${scene.id}`}
          className={clsx(SCENE_GRID_CLASS, flip && SCENE_GRID_FLIP)}
        >
          <div data-centred="" className={SCENE_SPAN_CLASS}>
            <div
              role="img"
              aria-label={scene.description}
              data-scene-canvas=""
              data-poster={shown}
              className={SCENE_CANVAS_CLASS}
            >
              {isVideo ? (
                <>
                  <img
                    src={RUNWAY_SCENE_CLIP.poster}
                    width={720}
                    height={1280}
                    alt=""
                    loading="lazy"
                    decoding="async"
                    draggable={false}
                    data-scene-poster="end"
                    className={FILL}
                  />
                  {live && !broken ? (
                    <RunwayScrub
                      track={track}
                      stage={stage}
                      onFrame={() => video.current?.onFrame()}
                      onFail={() => video.current?.onFail()}
                      className={clsx(
                        FILL,
                        FADE,
                        phase === "drawn" ? "opacity-100" : "opacity-0",
                      )}
                    />
                  ) : null}
                </>
              ) : (
                <>
                  <Poster id={scene.id} frame="end" />
                  {running && poster === "start" ? (
                    <Poster
                      id={scene.id}
                      frame="start"
                      className={clsx(
                        FADE,
                        phase === "fallback" ? "opacity-0" : "opacity-100",
                      )}
                    />
                  ) : null}
                  {live && phase !== "fallback" ? (
                    <canvas
                      ref={canvas}
                      aria-hidden="true"
                      className={clsx(
                        "absolute inset-0 block size-full",
                        FADE,
                        phase === "drawn" ? "opacity-100" : "opacity-0",
                      )}
                    />
                  ) : null}
                </>
              )}
            </div>
          </div>
          <Reveal data-scene-text="" className={SCENE_TEXT_CLASS}>
            <h3 className={clsx(ty("chapter"), SCENE_TITLE_CLASS)}>
              {scene.title}
            </h3>
            <p className={clsx(ty("lead"), SCENE_LEAD_CLASS)}>
              {scene.description}
            </p>
          </Reveal>
        </div>
      </div>
      <div aria-hidden="true" className={SCENE_SCRUB_CLASS} />
    </section>
  );
}

// See It First: the centred header, then the three scenes one after another,
// Scene 2 mirrored.
export function ScrollScenes() {
  const copy = SECTION_COPY.scenes;
  return (
    <Section id="scenes" labelledBy="scenes-heading">
      <SectionHeader {...copy} pattern="centred" titleId="scenes-heading" />
      <div data-scenes="" className={SCENES_BLOCK_CLASS}>
        {SCENES.map((scene, index) => (
          <SceneStage
            key={scene.id}
            scene={scene}
            flip={index === 1}
            index={index}
          />
        ))}
      </div>
    </Section>
  );
}
