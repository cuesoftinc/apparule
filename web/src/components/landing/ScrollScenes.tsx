"use client";

import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { SCENES, SECTION_COPY, type Scene } from "./landing-content";
import { TYPE } from "./landing-type";
import { Section, SectionHeader } from "./parts";
import { registerSurface, type SurfaceStatus } from "./scenes/sceneManager";

// Phone and tablet stack the photo over its text; the two-column card of the
// desktop master starts where the container can hold its 520 + 582 columns
// (1024). The stacked photo keeps the master's 520:512 ratio and is capped to
// the pinned stage height, so the card fills the stage on iPad portrait
// (744 and 834) without overflowing a short window.
export const SCENE_CARD_CLASS =
  "grid w-full grid-cols-1 gap-5 rounded-[20px] border border-ln-line bg-ln-raised p-[17px] min-[744px]:gap-6 min-[744px]:p-6 min-[1024px]:grid-cols-[minmax(0,520fr)_minmax(0,582fr)] min-[1024px]:items-center min-[1024px]:gap-12";
export const SCENE_PHOTO_CLASS =
  "relative aspect-[327/360] overflow-hidden rounded-[14px] min-[744px]:mx-auto min-[744px]:aspect-[520/512] min-[744px]:w-[min(100%,calc((100svh-var(--landing-nav-h)-11rem)*520/512))] min-[1024px]:w-full";
export const SCENE_PHOTO_FLIP_CLASS = "min-[1024px]:order-2";
export const SCENE_TEXT_CLASS = "flex min-w-0 flex-col gap-2 min-[1024px]:px-4";

// One scene: a tall track whose scroll position plays a three.js scene in a
// sticky canvas. Only the title and the caption of the moment show.
function SceneStage({ scene, flip }: { scene: Scene; flip: boolean }) {
  const track = useRef<HTMLElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const [status, setStatus] = useState<SurfaceStatus>("loading");

  useEffect(() => {
    const trackEl = track.current;
    const canvasEl = canvas.current;
    if (!trackEl || !canvasEl) return;
    return registerSurface({
      id: scene.id,
      track: trackEl,
      canvas: canvasEl,
      onStatus: setStatus,
    });
  }, [scene]);

  return (
    <section
      ref={track}
      data-scene={scene.id}
      aria-label={scene.title}
      className="relative h-[300svh] max-[743px]:h-[240svh] motion-reduce:h-auto"
    >
      <div className="sticky top-(--landing-nav-h) flex h-[calc(100svh-var(--landing-nav-h))] items-center motion-reduce:static motion-reduce:h-auto">
        <div className={SCENE_CARD_CLASS}>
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
                  TYPE.caption,
                  "pointer-events-none absolute inset-0 grid place-items-center",
                )}
              >
                Loading the 3D scene
              </p>
            ) : null}
            {status === "unavailable" ? (
              <div className="absolute inset-0 grid place-items-center bg-ln-surface p-6">
                <p className={TYPE.bodyStrong}>
                  This device cannot draw the 3D scene.
                </p>
              </div>
            ) : null}
          </div>
          <div className={SCENE_TEXT_CLASS}>
            <h3 className={TYPE.heading}>{scene.title}</h3>
            <p className={TYPE.body}>{scene.description}</p>
          </div>
        </div>
      </div>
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
