"use client";

import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { Container, SectionHeader } from "./parts";
import { Reveal } from "./motion/Reveal";
import {
  prefersReducedMotion,
  slowConnection,
  supportsMotion,
  watchReducedMotion,
} from "./motion/env";
import { RunwayScrub } from "./RunwayScrub";
import {
  EVENT_PICTURES,
  RUNWAY_EVENTS,
  eventPicture,
  eventStill,
  type RunwayEvent,
} from "./runway-events";
import {
  SCENE_ASPECT_VIDEO,
  SCENE_CANVAS_CLASS,
  SCENE_GRID_CLASS,
  SCENE_SCRUB_CLASS,
  SCENE_SPAN_CLASS,
  SCENE_STAGE_CLASS,
  SCENE_TEXT_CLASS,
  SCENE_TRACK_CLASS,
  SCENES_BLOCK_CLASS,
  VIDEO_FIRST_FRAME_MS,
} from "./ScrollScenes";
import { ty } from "./landing-type";

// Fashion Weeks and Runways: four sample runway shows, each a scroll track with
// a sticky stage under the nav, the same card as See It First. The slot holds
// the walk, scrubbed by the scroll (RunwayScrub), over its first frame; the
// text beside it (under it on phones) is the show's name, date, city, designer
// and look, and the four pictures of its venue (the runway, front row,
// photographers' pit, backstage). The slot is the clip's own 9:16 at every
// width, so no show changes the card's shape. Reduce Motion, a slow connection
// or no first frame leave the still.

/**
 * Phones keep 350 px of the stage for the card's padding, the show's details and
 * its four pictures. A portrait tablet stacks the slot over the text and gives
 * the card the stage less 12 px above and below, so no empty band shows while it
 * is pinned; the slot takes what the details and pictures (about 340 px) leave.
 */
const EVENT_VARS = [
  "[--sc-pad:16px] [--sc-frac:1] [--sc-hmax:min(451px,max(220px,calc(var(--sc-stage)_-_350px)))]",
  "[--sc-slotw:min(calc((100cqw_-_2_*_var(--sc-pad)_-_2px)_*_var(--sc-frac)),calc(var(--sc-hmax)_*_var(--sc-aspect)))]",
  "[--sc-h:calc(var(--sc-slotw)_/_var(--sc-aspect))]",
  "[--sc-card:calc(var(--sc-h)_+_2_*_var(--sc-pad)_+_2px)]",
  "min-[744px]:[--sc-pad:24px] min-[744px]:[--sc-frac:0.5] min-[744px]:[--sc-hmax:calc(var(--sc-stage)_-_74px)]",
  "min-[1180px]:[--sc-frac:0.58]",
  "min-[744px]:max-[1180px]:portrait:[--sc-frac:1]",
  "min-[744px]:max-[1180px]:portrait:[--sc-hmax:calc(var(--sc-stage)_-_425px)]",
  "min-[744px]:max-[1180px]:portrait:[--sc-card:calc(var(--sc-stage)_-_24px)]",
].join(" ");

/** The card on a portrait tablet: stacked, and filling the stage. */
const CARD_PORTRAIT =
  "min-[744px]:max-[1180px]:portrait:flex-col! min-[744px]:max-[1180px]:portrait:items-stretch! min-[744px]:max-[1180px]:portrait:min-h-[calc(var(--sc-stage)_-_24px)]";

const FILL = "absolute inset-0 block size-full object-cover";
const FADE =
  "transition-opacity duration-300 ease-standard motion-reduce:transition-none";

function mayRun(): boolean {
  return supportsMotion() && !prefersReducedMotion() && !slowConnection();
}

type Phase = "still" | "waiting" | "drawn" | "fallback";

function EventStage({
  event,
  flip,
  index,
}: {
  event: RunwayEvent;
  flip: boolean;
  index: number;
}) {
  const track = useRef<HTMLElement>(null);
  const stage = useRef<HTMLDivElement>(null);
  const video = useRef<{ onFrame(): void; onFail(): void } | null>(null);
  const [live, setLive] = useState(false);
  const [phase, setPhase] = useState<Phase>("still");
  const [broken, setBroken] = useState(false);

  useEffect(() => {
    const decide = () => setLive(mayRun());
    decide();
    return watchReducedMotion(decide);
  }, []);

  useEffect(() => {
    const stageEl = stage.current;
    if (!live || !stageEl) {
      setPhase("still");
      return;
    }
    setPhase("waiting");
    let drawn = false;
    let timer = 0;
    const fail = () => {
      if (drawn) return;
      window.clearTimeout(timer);
      seen.disconnect();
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
      timer = entry.isIntersecting
        ? window.setTimeout(fail, VIDEO_FIRST_FRAME_MS)
        : 0;
    });
    seen.observe(stageEl);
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
  }, [live]);

  const title = `${event.name}, ${event.city}`;
  return (
    <section
      ref={track}
      data-event={event.id}
      data-track={`event-${event.id}`}
      aria-label={title}
      className={clsx(
        SCENE_TRACK_CLASS,
        EVENT_VARS,
        "[container-type:inline-size]",
        SCENE_ASPECT_VIDEO,
        index === 0 ? "mt-(--ln-header-gap)" : "mt-(--ln-block-gap)",
      )}
    >
      <div
        ref={stage}
        data-stage={`event-${event.id}`}
        data-phase={phase}
        className={SCENE_STAGE_CLASS}
      >
        <div
          data-grid={`event-${event.id}`}
          className={clsx(
            SCENE_GRID_CLASS,
            flip && "min-[744px]:flex-row-reverse",
            CARD_PORTRAIT,
          )}
        >
          <div
            data-centred=""
            className={clsx(
              SCENE_SPAN_CLASS,
              "min-[744px]:max-[1180px]:portrait:mx-auto!",
            )}
          >
            <div
              role="img"
              aria-label={`${event.look} walking the runway at ${event.name}`}
              data-scene-canvas=""
              className={SCENE_CANVAS_CLASS}
            >
              <img
                src={eventStill(event.id)}
                width={720}
                height={1280}
                alt=""
                loading="lazy"
                decoding="async"
                draggable={false}
                data-event-still=""
                className={clsx(FILL, "hidden motion-reduce:block")}
              />
              <img
                src={event.clip.poster}
                width={720}
                height={1280}
                alt=""
                loading="lazy"
                decoding="async"
                draggable={false}
                data-scene-poster="end"
                className={clsx(FILL, "motion-reduce:hidden")}
              />
              {live && !broken ? (
                <RunwayScrub
                  clip={event.clip}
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
            </div>
          </div>
          <Reveal data-scene-text="" className={SCENE_TEXT_CLASS}>
            <p className={ty("eyebrow")}>
              Sample show · {event.date}
              <span className="min-[744px]:hidden"> · {event.city}</span>
            </p>
            <h3 className={clsx(ty("chapter"), "mt-2 text-balance")}>
              {event.name}
            </h3>
            <dl className={clsx(ty("body"), "mt-3 grid gap-1")}>
              <Detail
                term="City"
                detail={event.city}
                className="max-[744px]:hidden"
              />
              <Detail term="Designer" detail={event.designer} />
              <Detail term="Look" detail={event.look} />
            </dl>
            <ul
              className={clsx(
                "mt-4 grid grid-cols-4 gap-2 min-[744px]:mt-5 min-[744px]:grid-cols-2 min-[1180px]:grid-cols-4",
                "min-[744px]:max-[1180px]:portrait:grid-cols-4",
              )}
              aria-label={`${event.name}, around the venue`}
            >
              {EVENT_PICTURES.map((picture) => (
                <li key={picture.kind} className="min-w-0">
                  <figure className="m-0">
                    <img
                      src={eventPicture(event.id, picture.kind)}
                      width={600}
                      height={400}
                      alt={`${picture.label} at ${event.name}, ${event.venue}`}
                      loading="lazy"
                      decoding="async"
                      draggable={false}
                      className="aspect-[3/2] w-full rounded-lg object-cover min-[744px]:rounded-xl"
                    />
                    <figcaption
                      className={clsx(
                        ty("label"),
                        "mt-1.5 max-[744px]:mt-1 max-[744px]:text-[10px]! max-[744px]:leading-3!",
                      )}
                    >
                      {picture.label}
                    </figcaption>
                  </figure>
                </li>
              ))}
            </ul>
          </Reveal>
        </div>
      </div>
      <div aria-hidden="true" className={SCENE_SCRUB_CLASS} />
    </section>
  );
}

function Detail({
  term,
  detail,
  className,
}: {
  term: string;
  detail: string;
  className?: string;
}) {
  return (
    <div className={clsx("flex flex-wrap gap-x-2", className)}>
      <dt className="text-ln-text-2">{term}</dt>
      <dd className="m-0 font-semibold">{detail}</dd>
    </div>
  );
}

export function RunwayEvents() {
  return (
    <section
      id="fashion-weeks"
      aria-labelledby="fashion-weeks-heading"
      data-section=""
      className="relative w-full scroll-mt-(--landing-nav-h) bg-ln-ground pt-(--ln-section-y)"
    >
      <Container>
        <SectionHeader
          title="Fashion Weeks and Runways"
          titleId="fashion-weeks-heading"
          pattern="centred"
        />
      </Container>
      <Container>
        <div data-events="" className={SCENES_BLOCK_CLASS}>
          {RUNWAY_EVENTS.map((event, index) => (
            <EventStage
              key={event.id}
              event={event}
              flip={index % 2 === 1}
              index={index}
            />
          ))}
        </div>
      </Container>
    </section>
  );
}
