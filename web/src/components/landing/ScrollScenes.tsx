// ui-standard: px-locked (the landing frame is drawn in px, so its spacing and radii stay px)
"use client";

import { N_ } from "@/i18n/marker";
import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { SCENES, SECTION_COPY, type Scene } from "./landing-content";
import { ty } from "./landing-type";
import { Container, Section, SectionHeader } from "./parts";
import { registerSurface, type SurfaceStatus } from "./scenes/sceneManager";
import { OBJECTS } from "./landing-objects";
import { Reveal } from "./motion/Reveal";
import { SplitWords } from "./motion/SplitWords";
import { landingAsset } from "@/lib/public-asset";
import { useNear } from "./use-near";

// No card and no frame: under 1024 the render fills the stage's width above the text; from 1024 it fills its
// half of the screen to the edge, top to bottom, with the text on the other half and the section's padding on the text side only.
// The stage has no top padding and the scenes have no gap, so one scene's render ends where the next one's starts; the glass nav floats over the render.
export const SCENE_ROW_CLASS =
  "grid h-full w-full grid-cols-1 grid-rows-[minmax(0,1fr)_auto] min-[1024px]:grid-cols-2 min-[1024px]:grid-rows-1 min-[1024px]:items-stretch";
export const SCENE_PHOTO_CLASS =
  "relative min-h-[24rem] overflow-hidden min-[1024px]:min-h-0 still:min-[1024px]:min-h-[48rem]";
export const SCENE_PHOTO_FLIP_CLASS = "min-[1024px]:order-2";
export const SCENE_TEXT_CLASS =
  "flex min-w-0 flex-col justify-center gap-3 px-5 pt-6 pb-[calc(1.5rem_+_100lvh_-_100svh)] min-[744px]:gap-4 min-[744px]:px-8 min-[1024px]:gap-5 min-[1024px]:py-0 min-[1024px]:pb-0 min-[1024px]:pl-12 min-[1024px]:pr-[max(2rem,calc((100vw-1264px)/2+2rem))]";
export const SCENE_TEXT_FLIP_CLASS =
  "min-[1024px]:pl-[max(2rem,calc((100vw-1264px)/2+2rem))] min-[1024px]:pr-12";
export const SCENE_STAGE_CLASS =
  "sticky top-0 flex h-screen items-stretch supports-[height:100lvh]:h-lvh still:static still:h-auto";
export const SCENE_SCRUB_CLASS =
  "h-[140lvh] min-[744px]:h-[200lvh] still:hidden";

const POSTER_THEMES = ["light", "dark"] as const;

/** The scene's own first frame, until its canvas holds one: the same framing as the live canvas, per theme and screen band. */
function ScenePoster({ scene }: { scene: Scene }) {
  // below the fold: fetched when the scene is near, not at parse (use-near.ts)
  const [ref, near] = useNear<HTMLDivElement>();
  return (
    <div
      ref={ref}
      aria-hidden="true"
      data-scene-poster=""
      className="absolute inset-0"
    >
      {POSTER_THEMES.map((theme) =>
        near ? (
          <div key={theme} data-ln-theme={theme} className="absolute inset-0">
            <picture>
              <source
                media="(min-width: 1024px)"
                srcSet={landingAsset(
                  `/landing/scenes/${scene.id}-start-${theme}-desktop.avif`,
                )}
              />
              <source
                media="(min-width: 744px)"
                srcSet={landingAsset(
                  `/landing/scenes/${scene.id}-start-${theme}-tablet.avif`,
                )}
              />
              <img
                src={landingAsset(
                  `/landing/scenes/${scene.id}-start-${theme}-phone.avif`,
                )}
                alt=""
                draggable={false}
                decoding="async"
                className="block size-full object-cover"
              />
            </picture>
          </div>
        ) : null,
      )}
    </div>
  );
}

// One scene: a tall track whose scroll position plays a three.js scene in a
// sticky canvas. The stage is pinned one screen tall (100lvh, 100vh where lvh
// is not supported, so the bars never change its height) with the glass nav floating over it and the render and text
// filling the room under the nav, as Apple pins its product stages; only the title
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
        <div className={SCENE_ROW_CLASS}>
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
          {/* the title's words slide up and the sentence follows as the stage arrives, as every section header does */}
          <div
            className={clsx(SCENE_TEXT_CLASS, flip && SCENE_TEXT_FLIP_CLASS)}
          >
            {/* the reveal is the words themselves, not the full-height column, so it plays as they come into view */}
            <Reveal from="group" className="flex flex-col gap-[inherit]">
              <h3 data-words="" className={ty("section")}>
                <SplitWords text={scene.title} />
              </h3>
              <p className={ty("lead")}>{scene.description}</p>
            </Reveal>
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
      bare
      labelledBy="scenes-heading"
    >
      <div className="flex flex-col">
        <Container className="pb-10">
          <SectionHeader {...copy} titleId="scenes-heading" pattern="centred" />
        </Container>
        {SCENES.map((scene, index) => (
          <SceneStage key={scene.id} scene={scene} flip={index === 1} />
        ))}
      </div>
    </Section>
  );
}
