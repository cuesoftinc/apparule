"use client";

import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { CheckMark } from "./landing-glyphs";
import { SCENES, SECTION_COPY, type Scene } from "./landing-content";
import { ty } from "./landing-type";
import { Section, SectionHeader } from "./parts";
import { registerSurface, type SurfaceStatus } from "./scenes/sceneManager";

// The card stacks photo over text below 1024; from 1024 the photo takes 58% of the card with the text beside it.
// The photo keeps the master's 520:512 ratio and never outgrows the room under the pinned stage.
export const SCENE_CARD_CLASS =
  "grid w-full grid-cols-1 gap-5 rounded-[20px] border border-ln-line bg-ln-raised p-[17px] min-[744px]:gap-6 min-[744px]:p-6 min-[1024px]:items-center min-[1024px]:justify-center min-[1024px]:gap-12 min-[1024px]:[--scene-photo:min(58%,calc((100svh-var(--landing-nav-h)-6rem)*520/512))]";
export const SCENE_CARD_COLS_CLASS =
  "min-[1024px]:grid-cols-[var(--scene-photo)_minmax(0,28rem)]";
export const SCENE_CARD_COLS_FLIP_CLASS =
  "min-[1024px]:grid-cols-[minmax(0,28rem)_var(--scene-photo)]";
export const SCENE_PHOTO_CLASS =
  "relative aspect-[327/360] overflow-hidden rounded-[14px] min-[744px]:mx-auto min-[744px]:aspect-[520/512] min-[744px]:w-[min(100%,calc((100svh-var(--landing-nav-h)-16rem)*520/512))] min-[1024px]:mx-0 min-[1024px]:w-full";
export const SCENE_PHOTO_FLIP_CLASS = "min-[1024px]:order-2";
export const SCENE_TEXT_CLASS =
  "flex min-w-0 flex-col gap-3 min-[744px]:gap-4 min-[1024px]:gap-5";
export const SCENE_STAGE_CLASS =
  "sticky top-[calc(var(--landing-nav-h)+1rem)] min-[744px]:top-[calc(var(--landing-nav-h)+1.5rem)] motion-reduce:static";
export const SCENE_SCRUB_CLASS =
  "h-[140svh] min-[744px]:h-[200svh] motion-reduce:hidden";

// One scene: a tall track whose scroll position plays a three.js scene in a
// sticky canvas. Beside it, the title, the sentence, a second line and three
// short facts (C88: the text column is filled with more copy); stacked under
// the canvas below 1024, the title and the sentence.
function SceneStage({ scene, flip }: { scene: Scene; flip: boolean }) {
  const track = useRef<HTMLElement>(null);
  const stage = useRef<HTMLDivElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const [status, setStatus] = useState<SurfaceStatus>("loading");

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
            {status === "loading" ? (
              <p
                className={clsx(
                  ty("caption"),
                  "pointer-events-none absolute inset-0 grid place-items-center",
                )}
              >
                Loading the 3D scene
              </p>
            ) : null}
            {status === "unavailable" ? (
              <div className="absolute inset-0 grid place-items-center bg-ln-surface p-6">
                <p className={ty("bodyStrong")}>
                  This device cannot draw the 3D scene.
                </p>
              </div>
            ) : null}
          </div>
          <div className={SCENE_TEXT_CLASS}>
            <h3 className={ty("section")}>{scene.title}</h3>
            <p className={ty("lead")}>{scene.description}</p>
            {/* the second line and the facts fill the text column beside the canvas; stacked under it (below 1024) the card must fit the window */}
            <p className={clsx(ty("lead"), "max-[1023px]:hidden")}>
              {scene.detail}
            </p>
            <ul className="m-0 flex list-none flex-col p-0 max-[1023px]:hidden">
              {scene.points.map((point, index) => (
                <li
                  key={point}
                  className={clsx(
                    "flex items-center gap-3 py-3",
                    index > 0 && "border-t border-ln-line",
                  )}
                >
                  <span className="grid size-6 shrink-0 place-items-center rounded-full bg-ln-fits-tint">
                    <CheckMark className="text-ln-fits" />
                  </span>
                  <span className={ty("heading")}>{point}</span>
                </li>
              ))}
            </ul>
          </div>
        </div>
      </div>
      <div aria-hidden="true" className={SCENE_SCRUB_CLASS} />
    </section>
  );
}

// See It First: three real three.js scenes, each driven by its own scroll
// track, each with its title and one sentence. A person who asks for less motion gets each scene frozen on its
// final frame (the same render, drawn once); a media query picks the layout,
// so the first paint is already right.
export function ScrollScenes() {
  const copy = SECTION_COPY.scenes;
  return (
    <Section id="scenes" tone="surface" labelledBy="scenes-heading">
      <div className="flex flex-col gap-10">
        <SectionHeader {...copy} titleId="scenes-heading" />
        {SCENES.map((scene, index) => (
          <SceneStage key={scene.id} scene={scene} flip={index === 1} />
        ))}
      </div>
    </Section>
  );
}
