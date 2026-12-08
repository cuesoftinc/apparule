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
import { registerSurface, sceneProgress } from "./scenes/sceneManager";
import type { SceneId } from "./scenes/scene-math";

// See It First (spec C85 P5, §1.8): three scenes, each a scroll track with a
// sticky stage under the nav. The stage has no box: the canvas stands on the
// page ground beside big type (C88), and under it a poster always holds the
// picture. The server HTML shows the finished poster; when the scene can run
// the client swaps in the start poster while the stage is still far away, and
// the canvas fades in over it after its first frame. Reduce Motion, no WebGL,
// a slow connection or no first frame 2.5 s after the stage is reached leave
// the finished poster, with no canvas and no text.

/** The track: 120svh under 744, 130svh from 744; under Reduce Motion it is the stage's own height. */
export const SCENE_TRACK_CLASS =
  "relative motion-safe:h-[120svh] motion-safe:min-[744px]:h-[130svh]";
/** The stage: sticky under the nav, one screen minus the nav tall; static under Reduce Motion. */
export const SCENE_STAGE_CLASS =
  "sticky top-(--landing-nav-h) h-[calc(100svh-var(--landing-nav-h))] motion-reduce:static";
/** The stage's grid: the canvas and the text in one row from 744, the text under the canvas below 744. */
export const SCENE_GRID_CLASS =
  "ln-grid h-full content-center gap-y-5 min-[744px]:items-center";
/** The canvas box: 361 × clamp(240, stage − 280, 451) under 744, min(580, stage − 96) to 1179, stage − 96 from 1180. */
export const SCENE_CANVAS_CLASS =
  "relative col-[1/5] row-start-1 h-[clamp(240px,calc(100svh-var(--landing-nav-h)-280px),451px)] min-[744px]:h-[min(580px,calc(100svh-var(--landing-nav-h)-96px))] min-[1180px]:h-[calc(100svh-var(--landing-nav-h)-96px)]";
/** Canvas columns: 1 to 5 of 8, 1 to 7 of 12; Scene 2 flips to 4 to 8 and 6 to 12. */
export const SCENE_CANVAS_COLS = {
  start: "min-[744px]:col-[1/6] min-[1180px]:col-[1/8]",
  flip: "min-[744px]:col-[4/9] min-[1180px]:col-[6/13]",
} as const;
/** The text: under the canvas below 744; beside it from 744, centred on it. */
export const SCENE_TEXT_CLASS =
  "col-[1/5] row-start-2 flex min-w-0 flex-col min-[744px]:row-start-1";
/** Text columns: 6 to 8 of 8, 9 to 12 of 12; Scene 2 takes 1 to 3 and 1 to 4. */
export const SCENE_TEXT_COLS = {
  start: "min-[744px]:col-[6/9] min-[1180px]:col-[9/13]",
  flip: "min-[744px]:col-[1/4] min-[1180px]:col-[1/5]",
} as const;

const FADE =
  "transition-opacity duration-300 ease-standard motion-reduce:transition-none";
const FILL = "absolute inset-0 block size-full object-contain";

// ---- posters (A3) -----------------------------------------------------------

export const POSTER_THEMES = ["light", "dark"] as const;
export const POSTER_FRAMES = ["start", "end"] as const;
/** Each band's poster, at twice the band's canvas box at its design width (the phone at the phone renderer's 1.5). */
export const POSTER_BANDS = {
  desktop: { media: "(min-width: 1180px)", width: 1380, height: 1480 },
  tablet: { media: "(min-width: 744px)", width: 928, height: 1160 },
  phone: { media: null, width: 542, height: 677 },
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

function SceneStage({ scene, flip }: { scene: Scene; flip: boolean }) {
  const track = useRef<HTMLElement>(null);
  const stage = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const [live, setLive] = useState(false);
  const [phase, setPhase] = useState<Phase>("still");
  const [fromStart, setFromStart] = useState(true);

  useEffect(() => {
    const decide = () => setLive(mayRun());
    decide();
    return watchReducedMotion(decide);
  }, []);

  useEffect(() => {
    const trackEl = track.current;
    const stageEl = stage.current;
    const canvasEl = canvas.current;
    if (!live || !trackEl || !stageEl || !canvasEl) {
      setPhase("still");
      return;
    }
    setFromStart(sceneProgress(trackEl, stageEl) < 0.5);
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
  return (
    <section
      ref={track}
      data-scene={scene.id}
      data-track={`scene-${scene.id}`}
      aria-label={scene.title}
      className={SCENE_TRACK_CLASS}
    >
      <div
        ref={stage}
        data-stage={`scene-${scene.id}`}
        data-phase={phase}
        className={SCENE_STAGE_CLASS}
      >
        <div data-grid={`scene-${scene.id}`} className={SCENE_GRID_CLASS}>
          <div
            role="img"
            aria-label={scene.description}
            data-scene-canvas=""
            className={clsx(
              SCENE_CANVAS_CLASS,
              flip ? SCENE_CANVAS_COLS.flip : SCENE_CANVAS_COLS.start,
            )}
          >
            <Poster id={scene.id} frame="end" />
            {running && fromStart ? (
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
          <Reveal
            data-scene-text=""
            className={clsx(
              SCENE_TEXT_CLASS,
              flip ? SCENE_TEXT_COLS.flip : SCENE_TEXT_COLS.start,
            )}
          >
            <h3 className={ty("chapter")}>{scene.title}</h3>
            <p className={clsx(ty("lead"), "mt-(--ln-title-gap)")}>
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
      <div className="mt-(--ln-header-gap)">
        {SCENES.map((scene, index) => (
          <SceneStage key={scene.id} scene={scene} flip={index === 1} />
        ))}
      </div>
    </Section>
  );
}
