// ui-standard: px-locked (the landing frame is drawn in px, so its spacing and radii stay px)
"use client";

import { N_ } from "@/i18n/marker";
import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { SCENES, SECTION_COPY, type Scene } from "./landing-content";
import { ty } from "./landing-type";
import { Section, SectionHeader } from "./parts";
import { registerSurface, type SurfaceStatus } from "./scenes/sceneManager";
import { OBJECTS } from "./landing-objects";

// The card stacks photo over text below 1024; from 1024 the photo takes 58% of the card with the text beside it.
// The photo keeps the master's 520:512 ratio and never outgrows the room under the pinned stage.
export const SCENE_CARD_CLASS =
  "grid w-full grid-cols-1 gap-5 rounded-[20px] border border-ln-line bg-ln-raised p-[17px] max-[743px]:-mx-5 max-[743px]:w-[calc(100%+2.5rem)] max-[743px]:rounded-none max-[743px]:border-x-0 max-[743px]:p-0 max-[743px]:pb-5 min-[744px]:gap-6 min-[744px]:p-6 min-[1024px]:items-center min-[1024px]:justify-center min-[1024px]:gap-12 min-[1024px]:[--scene-photo:min(58%,calc((100svh-var(--landing-nav-h)-6rem)*520/512))]";
export const SCENE_CARD_COLS_CLASS =
  "min-[1024px]:grid-cols-[var(--scene-photo)_minmax(0,28rem)]";
export const SCENE_CARD_COLS_FLIP_CLASS =
  "min-[1024px]:grid-cols-[minmax(0,28rem)_var(--scene-photo)]";
export const SCENE_PHOTO_CLASS =
  "relative aspect-[327/360] overflow-hidden rounded-[14px] max-[743px]:aspect-[390/430] max-[743px]:rounded-none min-[744px]:mx-auto min-[744px]:aspect-[520/512] min-[744px]:w-[min(100%,calc((100svh-var(--landing-nav-h)-16rem)*520/512))] min-[1024px]:mx-0 min-[1024px]:w-full";
export const SCENE_PHOTO_FLIP_CLASS = "min-[1024px]:order-2";
export const SCENE_TEXT_CLASS =
  "flex min-w-0 flex-col gap-3 max-[743px]:px-5 min-[744px]:gap-4 min-[1024px]:gap-5";
export const SCENE_STAGE_CLASS =
  "sticky top-0 flex h-screen items-center pt-(--landing-nav-h) pb-3 supports-[height:100svh]:h-svh motion-reduce:static motion-reduce:h-auto motion-reduce:pt-0 motion-reduce:pb-0";
export const SCENE_SCRUB_CLASS =
  "h-[140svh] min-[744px]:h-[200svh] motion-reduce:hidden";

const POSTER_THEMES = ["light", "dark"] as const;

/** The scene's own first frame, until its canvas holds one: the same framing as the live canvas, per theme and screen band. */
function ScenePoster({ scene }: { scene: Scene }) {
  return (
    <div aria-hidden="true" data-scene-poster="" className="absolute inset-0">
      {POSTER_THEMES.map((theme) => (
        <div key={theme} data-ln-theme={theme} className="absolute inset-0">
          <picture>
            <source
              media="(min-width: 1024px)"
              srcSet={`/landing/scenes/${scene.id}-start-${theme}-desktop.avif`}
            />
            <source
              media="(min-width: 744px)"
              srcSet={`/landing/scenes/${scene.id}-start-${theme}-tablet.avif`}
            />
            {/* eslint-disable-next-line @next/next/no-img-element -- a static first frame */}
            <img
              src={`/landing/scenes/${scene.id}-start-${theme}-phone.avif`}
              alt=""
              draggable={false}
              decoding="async"
              className="block size-full object-cover"
            />
          </picture>
        </div>
      ))}
    </div>
  );
}

// One scene: a tall track whose scroll position plays a three.js scene in a
// sticky canvas. The stage is pinned one screen tall (100svh, 100vh where svh
// is not supported) with the glass nav floating over it and the card centred
// in the room under the nav, as Apple pins its product stages; only the title
// and the caption of the moment show.
function SceneStage({ scene, flip }: { scene: Scene; flip: boolean }) {
  const track = useRef<HTMLElement>(null);
  const stage = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const [status, setStatus] = useState<SurfaceStatus>("loading");
  const [drawn, setDrawn] = useState(false);

  useEffect(() => {
    const trackEl = track.current;
    const stageEl = stage.current;
    const canvasEl = canvas.current;
    if (!trackEl || !stageEl || !canvasEl) return;
    return registerSurface({
      id: scene.id,
      track: trackEl,
      stage: stageEl,
      canvas: canvasEl,
      onStatus: setStatus,
      onFrame: () => setDrawn(true),
    });
  }, [scene]);

  return (
    <section
      ref={track}
      data-scene={scene.id}
      aria-label={scene.title}
      className="relative"
    >
      <div ref={stage} className={SCENE_STAGE_CLASS}>
        <div
          className={clsx(
            SCENE_CARD_CLASS,
            flip ? SCENE_CARD_COLS_FLIP_CLASS : SCENE_CARD_COLS_CLASS,
          )}
        >
          <div
            className={clsx(SCENE_PHOTO_CLASS, flip && SCENE_PHOTO_FLIP_CLASS)}
          >
            <canvas
              ref={canvas}
              role="img"
              aria-label={scene.description}
              className="absolute inset-0 block size-full"
            />
            {status !== "unavailable" && !drawn ? (
              <ScenePoster scene={scene} />
            ) : null}
            {status === "loading" ? (
              <p role="status" className="sr-only">
                {N_("Loading the 3D scene")}
              </p>
            ) : null}
            {status === "unavailable" ? (
              <div className="absolute inset-0 grid place-items-center bg-ln-surface p-6">
                <p className={ty("bodyStrong")}>
                  {N_("This device cannot draw the 3D scene.")}
                </p>
              </div>
            ) : null}
          </div>
          <div className={SCENE_TEXT_CLASS}>
            <h3 className={ty("section")}>{scene.title}</h3>
            <p className={ty("lead")}>{scene.description}</p>
          </div>
        </div>
      </div>
      <div aria-hidden="true" className={SCENE_SCRUB_CLASS} />
    </section>
  );
}

// See It First: the real three.js scenes, each driven by its own scroll
// track, each with its title and one sentence. A person who asks for less
// motion gets each scene frozen on its final frame (the same render, drawn
// once); a media query picks the layout, so the first paint is already right.
export function ScrollScenes() {
  const copy = SECTION_COPY.scenes;
  return (
    <Section
      id="scenes"
      ground="soft"
      objects={OBJECTS.scenes}
      screen
      labelledBy="scenes-heading"
    >
      <div className="flex flex-col gap-10">
        <SectionHeader {...copy} titleId="scenes-heading" pattern="centred" />
        {SCENES.map((scene, index) => (
          <SceneStage key={scene.id} scene={scene} flip={index === 1} />
        ))}
      </div>
    </Section>
  );
}
