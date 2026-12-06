"use client";

import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import {
  SCENE_RULES,
  SCENES,
  SECTION_COPY,
  type Scene,
} from "./landing-content";
import { TYPE } from "./landing-type";
import { IconWrap, Pill, Section, SectionHeader } from "./parts";
import { registerSurface, type SurfaceStatus } from "./scenes/sceneManager";

// One scene: a tall track whose scroll position plays a three.js scene in a
// sticky canvas. Only the title and the caption of the moment show.
function SceneStage({ scene }: { scene: Scene }) {
  const track = useRef<HTMLElement>(null);
  const canvas = useRef<HTMLCanvasElement>(null);
  const [caption, setCaption] = useState(0);
  const [status, setStatus] = useState<SurfaceStatus>("loading");

  useEffect(() => {
    const trackEl = track.current;
    const canvasEl = canvas.current;
    if (!trackEl || !canvasEl) return;
    return registerSurface({
      id: scene.id,
      track: trackEl,
      canvas: canvasEl,
      steps: scene.steps,
      onCaption: setCaption,
      onStatus: setStatus,
    });
  }, [scene]);

  return (
    <section
      ref={track}
      data-scene={scene.id}
      aria-label={`${scene.badge}: ${scene.title}`}
      className="relative h-[300svh] max-[743px]:h-[240svh] motion-reduce:h-auto"
    >
      <div className="sticky top-(--landing-nav-h) flex h-[calc(100svh-var(--landing-nav-h))] max-h-[860px] flex-col gap-3 py-3 motion-reduce:static motion-reduce:h-auto motion-reduce:max-h-none min-[744px]:gap-4 min-[744px]:py-4">
        <div className="flex items-center gap-3">
          <Pill>{scene.badge}</Pill>
          <h3 className={TYPE.heading}>{scene.title}</h3>
        </div>
        <div className="relative min-h-0 flex-1 overflow-hidden rounded-[20px] border border-ln-line bg-ln-ground motion-reduce:flex-none motion-reduce:aspect-[3/4] motion-reduce:min-[744px]:aspect-[16/10]">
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
            <div className="absolute inset-0 flex flex-col items-start justify-center gap-3 overflow-auto bg-ln-surface p-6">
              <p className={TYPE.bodyStrong}>
                This device cannot draw the 3D scene. Here is what it shows.
              </p>
              <ol className="m-0 flex list-decimal flex-col gap-1 pl-5">
                {scene.steps.map((step) => (
                  <li key={step.caption} className={TYPE.body}>
                    {step.caption}
                  </li>
                ))}
              </ol>
            </div>
          ) : null}
        </div>
        <p
          data-caption={caption}
          className={clsx(TYPE.body, "min-h-[42px] text-ln-text")}
        >
          {scene.steps[Math.min(caption, scene.steps.length - 1)].caption}
        </p>
      </div>
    </section>
  );
}

function RuleList({
  rules,
}: {
  rules: readonly {
    icon: "check" | "bookmark" | "shirt";
    title: string;
    body: string;
  }[];
}) {
  return (
    <ul
      data-grid="rules"
      className="m-0 grid list-none grid-cols-1 gap-4 p-0 min-[744px]:grid-cols-3 min-[744px]:gap-6"
    >
      {rules.map((rule) => (
        <li key={rule.title} className="flex min-w-0 items-start gap-3">
          <IconWrap name={rule.icon} size={36} />
          <div className="flex min-w-0 flex-1 flex-col gap-0.5">
            <p className={TYPE.bodyStrong}>{rule.title}</p>
            <p className={TYPE.caption}>{rule.body}</p>
          </div>
        </li>
      ))}
    </ul>
  );
}

// Scroll Scenes: three real three.js scenes, each driven by its own scroll
// track. A person who asks for less motion gets each scene frozen on its
// final frame (the same render, drawn once); a media query picks the layout,
// so the first paint is already right.
export function ScrollScenes() {
  const copy = SECTION_COPY.scenes;
  return (
    <Section id="scenes" tone="surface" labelledBy="scenes-heading">
      <div className="flex flex-col gap-10">
        <SectionHeader {...copy} titleId="scenes-heading" />
        {SCENES.map((scene) => (
          <SceneStage key={scene.id} scene={scene} />
        ))}
        <div className="flex flex-col gap-4 rounded-[20px] border border-ln-line bg-ln-raised p-6">
          <h3 className={TYPE.heading}>{SCENE_RULES.title}</h3>
          <RuleList rules={SCENE_RULES.rules} />
        </div>
      </div>
    </Section>
  );
}
