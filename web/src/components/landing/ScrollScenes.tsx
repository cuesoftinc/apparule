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
import { registerSurface } from "./scenes/sceneManager";
import type { SceneId } from "./scenes/scene-math";

// See It First (spec C85 P5, §1.8): three scenes, each a scroll track with a
// sticky stage under the nav. The stage has no box: the canvas stands on the
// page ground beside big type (C88), and under it a poster always holds the
// picture. The canvas box keeps its band's poster shape at every viewport, so
// a poster and the live canvas frame the figure the same way, and its edges
// fade into the ground, so no scene ever shows a hard box edge. The server
// HTML shows the finished poster; when the scene can run, the client swaps in
// the start poster only while the stage is more than one viewport away, and
// the canvas fades in over the poster after its first frame. Reduce Motion,
// no WebGL, a slow connection or no first frame 2.5 s after the stage is
// reached leave the finished poster, with no canvas and no text.

/**
 * The stage geometry, as custom properties on the scenes block (% is the
 * block's width wherever a track's margin reads it):
 * --sc-stage the stage, one screen under the nav;
 * --sc-span the canvas's columns: 4 of 4, 4 of 8 to 833, 5 of 8 to 1179, 7 of 12;
 * --sc-aspect the band's poster shape (361 × 451, 464 × 580, 690 × 740);
 * --sc-hmax the tallest the canvas may be: clamp(240, stage − 280, 451) on
 * phones, stage − 96 from 744;
 * --sc-h the canvas height; --sc-e the empty ground above the canvas in a
 * stage (centred from 744; on phones the stage is laid from the top, assuming
 * at most 200 px of text under the canvas).
 * The tracks overlap by that empty ground, so the section lead sits one
 * header gap above the first canvas and the canvases one block gap apart.
 */
export const SCENES_BLOCK_CLASS = [
  "[--sc-stage:calc(100svh_-_var(--landing-nav-h))]",
  "[--sc-span:100%] [--sc-aspect:0.800443] [--sc-hmax:min(451px,max(240px,calc(var(--sc-stage)_-_280px)))]",
  "[--sc-h:min(calc(var(--sc-span)_/_var(--sc-aspect)),var(--sc-hmax))]",
  "[--sc-e:max(16px,calc((var(--sc-stage)_-_var(--sc-h)_-_220px)_/_2))]",
  "min-[744px]:[--sc-span:calc((100%_-_140px)_/_2_+_60px)] min-[744px]:[--sc-aspect:0.8] min-[744px]:[--sc-hmax:calc(var(--sc-stage)_-_96px)]",
  "min-[744px]:[--sc-e:calc((var(--sc-stage)_-_var(--sc-h))_/_2)]",
  "min-[834px]:[--sc-span:calc((100%_-_140px)_*_5_/_8_+_80px)]",
  "min-[1180px]:[--sc-span:calc((100%_-_264px)_*_7_/_12_+_144px)] min-[1180px]:[--sc-aspect:0.932432]",
  "mt-[calc(var(--ln-header-gap)_-_var(--sc-e))] mb-[calc(0px_-_var(--sc-e))]",
].join(" ");
/** The track: 120svh under 744, 130svh from 744; under Reduce Motion it is the stage's own height. */
export const SCENE_TRACK_CLASS =
  "relative motion-safe:h-[120svh] motion-safe:min-[744px]:h-[130svh]";
/** Every track after the first starts so its canvas sits one block gap under the scene before. */
export const SCENE_NEXT_CLASS =
  "mt-[calc(var(--ln-block-gap)_-_2_*_var(--sc-e))]";
/** The stage: sticky under the nav, one screen minus the nav tall; static under Reduce Motion. */
export const SCENE_STAGE_CLASS =
  "sticky top-(--landing-nav-h) h-[calc(100svh-var(--landing-nav-h))] motion-reduce:static";
/** The stage's grid: on phones laid from the top with the text under the canvas; from 744 the canvas and the text in one row, centred. */
export const SCENE_GRID_CLASS =
  "ln-grid h-full content-start gap-y-5 pt-(--sc-e) min-[744px]:content-center min-[744px]:items-center min-[744px]:pt-0";
/** The canvas's span: its columns, with the canvas box centred in it. */
export const SCENE_SPAN_CLASS = "col-[1/5] row-start-1 min-w-0";
/** Span columns: 1 to 4 of 8 to 833, 1 to 5 of 8 to 1179, 1 to 7 of 12; Scene 2 flips to 5 to 8, 4 to 8 and 6 to 12. */
export const SCENE_CANVAS_COLS = {
  start: "min-[744px]:col-[1/5] min-[834px]:col-[1/6] min-[1180px]:col-[1/8]",
  flip: "min-[744px]:col-[5/9] min-[834px]:col-[4/9] min-[1180px]:col-[6/13]",
} as const;
/** The canvas box: the band's poster shape, as wide as its span allows under --sc-hmax, its edges fading into the ground. */
export const SCENE_CANVAS_CLASS =
  "relative mx-auto aspect-(--sc-aspect) w-[min(100%,calc(var(--sc-hmax)_*_var(--sc-aspect)))] [mask-image:linear-gradient(to_right,transparent,#000_10%,#000_90%,transparent),linear-gradient(to_bottom,transparent,#000_5%,#000_95%,transparent)] [mask-composite:intersect]";
/** The text: under the canvas below 744; beside it from 744, centred on it. */
export const SCENE_TEXT_CLASS =
  "col-[1/5] row-start-2 flex min-w-0 flex-col min-[744px]:row-start-1";
/** Text columns: 5 to 8 of 8 to 833, 6 to 8 to 1179, 9 to 12 of 12; Scene 2 takes 1 to 4, 1 to 3 and 1 to 4. */
export const SCENE_TEXT_COLS = {
  start: "min-[744px]:col-[5/9] min-[834px]:col-[6/9] min-[1180px]:col-[9/13]",
  flip: "min-[744px]:col-[1/5] min-[834px]:col-[1/4] min-[1180px]:col-[1/5]",
} as const;
/** The chapter title: balanced lines; across the desktop band it keeps the measure it has at 1440 (384 px at 56 px), so it wraps the same way at every desktop width. */
export const SCENE_TITLE_CLASS = "text-balance min-[1180px]:max-w-[6.86em]";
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

let canDraw: boolean | null = null;
/** The scene may run: no Reduce Motion, the connection is not slow and WebGL works (the tests' "off" mode stills only the entrances). */
function mayRun(): boolean {
  if (!supportsMotion() || prefersReducedMotion() || slowConnection())
    return false;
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
  next,
}: {
  scene: Scene;
  flip: boolean;
  next: boolean;
}) {
  const track = useRef<HTMLElement>(null);
  const stage = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const [live, setLive] = useState(false);
  const [phase, setPhase] = useState<Phase>("still");
  // the server's finished poster stays until the stage is a viewport away
  const [poster, setPoster] = useState<PosterFrame>("end");

  useEffect(() => {
    const decide = () => setLive(mayRun());
    decide();
    return watchReducedMotion(decide);
  }, []);

  // While the stage is more than one viewport away, its poster is the frame
  // the visitor will meet: the start below the screen, the finished one above.
  // Within a viewport it never changes, so a poster never rewinds on screen.
  useEffect(() => {
    const stageEl = stage.current;
    if (!live || !stageEl) return;
    const far = new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting) return;
        setPoster(entry.boundingClientRect.top > 0 ? "start" : "end");
      },
      { rootMargin: FAR_MARGIN },
    );
    far.observe(stageEl);
    return () => far.disconnect();
  }, [live]);

  useEffect(() => {
    const trackEl = track.current;
    const stageEl = stage.current;
    const canvasEl = canvas.current;
    if (!live || !trackEl || !stageEl || !canvasEl) {
      setPhase("still");
      return;
    }
    setPhase("waiting");
    let drawn = false;
    let timer = 0;
    let release = () => {};
    const fail = () => {
      if (drawn) return;
      window.clearTimeout(timer);
      seen.disconnect();
      release();
      release = () => {};
      setPhase("fallback");
    };
    // the first-frame clock runs only while the stage is on screen
    const seen = new IntersectionObserver(([entry]) => {
      if (drawn) return;
      window.clearTimeout(timer);
      timer = entry.isIntersecting
        ? window.setTimeout(fail, FIRST_FRAME_MS)
        : 0;
    });
    seen.observe(stageEl);
    release = registerSurface({
      id: scene.id,
      track: trackEl,
      stage: stageEl,
      canvas: canvasEl,
      onStatus: (status) => {
        if (status === "unavailable") fail();
      },
      onFrame: () => {
        if (drawn) return;
        drawn = true;
        window.clearTimeout(timer);
        seen.disconnect();
        setPhase("drawn");
      },
    });
    return () => {
      window.clearTimeout(timer);
      seen.disconnect();
      release();
    };
  }, [live, scene.id]);

  const running = live && phase !== "still";
  const shown: PosterFrame =
    running && poster === "start" && phase !== "fallback" ? "start" : "end";
  return (
    <section
      ref={track}
      data-scene={scene.id}
      data-track={`scene-${scene.id}`}
      aria-label={scene.title}
      className={clsx(SCENE_TRACK_CLASS, next && SCENE_NEXT_CLASS)}
    >
      <div
        ref={stage}
        data-stage={`scene-${scene.id}`}
        data-phase={phase}
        className={SCENE_STAGE_CLASS}
      >
        <div data-grid={`scene-${scene.id}`} className={SCENE_GRID_CLASS}>
          <div
            data-centred=""
            className={clsx(
              SCENE_SPAN_CLASS,
              flip ? SCENE_CANVAS_COLS.flip : SCENE_CANVAS_COLS.start,
            )}
          >
            <div
              role="img"
              aria-label={scene.description}
              data-scene-canvas=""
              data-poster={shown}
              className={SCENE_CANVAS_CLASS}
            >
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
            </div>
          </div>
          <Reveal
            data-scene-text=""
            className={clsx(
              SCENE_TEXT_CLASS,
              flip ? SCENE_TEXT_COLS.flip : SCENE_TEXT_COLS.start,
            )}
          >
            <h3 className={clsx(ty("chapter"), SCENE_TITLE_CLASS)}>
              {scene.title}
            </h3>
            <p className={clsx(ty("lead"), SCENE_LEAD_CLASS)}>
              {scene.description}
            </p>
          </Reveal>
        </div>
      </div>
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
            next={index > 0}
          />
        ))}
      </div>
    </Section>
  );
}
