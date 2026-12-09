"use client";

import {
  useCallback,
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type CSSProperties,
  type RefObject,
} from "react";
import clsx from "clsx";
import { DEVICE_SIZES, DeviceFrame, FRAME } from "./device/DeviceFrame";
import {
  Device,
  Recording,
  RecordingControl,
  useRecording,
  type Phase,
  type Player,
} from "./device/Recording";
import { HOW_PHONES, type Clip } from "./landing-clips";
import { SECTION_COPY, STEPS } from "./landing-content";
import { MEASURE, ty } from "./landing-type";
import { Reveal } from "./motion/Reveal";
import { Section, SectionHeader } from "./parts";

// How It Works (spec C85 P4). Header pattern A over the columns: from 744 the
// five steps stand in a column (cols 1 to 6 at desktop, 1 to 4 on tablets),
// each block 55svh (50svh on tablets) with its text centred in it, and one
// sticky iPhone (cols 8 to 11, or 5 to 8) centred in the viewport under the
// nav shows the active step's recording: the block whose centre is nearest
// the centre of the viewport below the nav. A step change cross-fades the
// screen in 300 ms and turns the step's 2 px rule from the hairline to the
// accent in 200 ms; no step text is ever dimmed. Under 744 the steps stack,
// each with its own device under its text. Every step has its own screen
// (§1.7 clips 1 to 5, or the clip's picture until A1 records it): five steps,
// five screens.

/** The clip of each step, in step order (§1.7, clips 1 to 5). */
export const STEP_CLIPS: readonly Clip[] = HOW_PHONES;

/** The height of the sticky device: the frame at the band's single size, plus its 56 px control row. */
const DEVICE_H = `(var(--ln-device-single) * ${FRAME.height} / ${FRAME.width} + 56px)`;

/** Centred in the viewport under the nav; never above the nav's edge. */
const STICKY: CSSProperties = {
  top: `max(var(--landing-nav-h), calc(var(--landing-nav-h) + (100svh - var(--landing-nav-h) - ${DEVICE_H}) / 2))`,
};

/**
 * The steps sit inside the device's track by half the device's overhang on a
 * step block, above the first and below the last, so the device is already
 * centred when step 1 is and still centred when step 5 is. The block is
 * `--how-step` tall (55svh, 50svh on tablets; none on phones, where the
 * device is not sticky and the margin is 0).
 */
const STEPS_INSET: CSSProperties = {
  marginBlock: `max(0px, calc((${DEVICE_H} - var(--how-step)) / 2))`,
};

/** The active step: the block whose centre is nearest the centre of the viewport below the nav. */
function useActiveStep(blocks: RefObject<(HTMLElement | null)[]>) {
  const [active, setActive] = useState(0);
  useLayoutEffect(() => {
    let frame = 0;
    const read = () => {
      frame = 0;
      const els = blocks.current ?? [];
      const first = els[0];
      if (!first) return;
      const nav =
        parseFloat(
          getComputedStyle(first).getPropertyValue("--landing-nav-h"),
        ) || 0;
      const centre = nav + (window.innerHeight - nav) / 2;
      let best = 0;
      let distance = Infinity;
      els.forEach((el, index) => {
        if (!el) return;
        const r = el.getBoundingClientRect();
        const d = Math.abs(r.top + r.height / 2 - centre);
        if (d < distance) {
          distance = d;
          best = index;
        }
      });
      setActive(best);
    };
    const schedule = () => {
      if (!frame) frame = requestAnimationFrame(read);
    };
    read();
    window.addEventListener("scroll", schedule, { passive: true });
    window.addEventListener("resize", schedule, { passive: true });
    return () => {
      window.removeEventListener("scroll", schedule);
      window.removeEventListener("resize", schedule);
      if (frame) cancelAnimationFrame(frame);
    };
  }, [blocks]);
  return active;
}

/**
 * The sticky device is engaged while it sits fully inside the viewport below
 * the nav, control row included: only then does a step count as active (its
 * rule turns accent and its recording plays), so nothing plays while part of
 * the device is still below the fold or under the nav (§P4 check).
 */
function useEngaged(box: RefObject<HTMLElement | null>) {
  const [engaged, setEngaged] = useState(false);
  useLayoutEffect(() => {
    let frame = 0;
    const read = () => {
      frame = 0;
      const el = box.current?.querySelector<HTMLElement>("[data-device]");
      if (!el || !el.getClientRects().length) return setEngaged(false);
      const nav =
        parseFloat(getComputedStyle(el).getPropertyValue("--landing-nav-h")) ||
        0;
      const r = el.getBoundingClientRect();
      setEngaged(r.top >= nav - 0.5 && r.bottom <= window.innerHeight + 0.5);
    };
    const schedule = () => {
      if (!frame) frame = requestAnimationFrame(read);
    };
    read();
    // the device's own entrance (its rise) ends without a scroll
    const el = box.current;
    window.addEventListener("scroll", schedule, { passive: true });
    window.addEventListener("resize", schedule, { passive: true });
    el?.addEventListener("transitionend", schedule);
    return () => {
      window.removeEventListener("scroll", schedule);
      window.removeEventListener("resize", schedule);
      el?.removeEventListener("transitionend", schedule);
      if (frame) cancelAnimationFrame(frame);
    };
  }, [box]);
  return engaged;
}

interface LayerState {
  phase: Phase;
  press: () => void;
}

/**
 * A screen's place in the cross-fade: the incoming screen fades in over the
 * outgoing one, which stays opaque under it until the fade is done, so the
 * screen never shows the black behind it mid-fade.
 */
type LayerMode = "shown" | "leaving" | "hidden";

const FADE_MS = 300;

/** One screen of the sticky device: its recording or picture, playing only while shown. */
function Layer({
  clip,
  index,
  mode,
  engaged,
  report,
}: {
  clip: Clip;
  index: number;
  mode: LayerMode;
  /** The device is fully in view: the shown screen may play. */
  engaged: boolean;
  report: (index: number, state: LayerState) => void;
}) {
  const shown = mode === "shown";
  const player = useRecording(clip, { active: shown && engaged });
  const { phase, press } = player;
  useEffect(() => {
    report(index, { phase, press });
  }, [report, index, phase, press]);
  return (
    <div
      data-layer={mode}
      data-layer-clip={clip.id ?? undefined}
      aria-hidden={shown ? undefined : true}
      className={clsx(
        "absolute inset-0",
        shown &&
          "z-2 opacity-100 transition-opacity duration-300 ease-standard motion-reduce:transition-none",
        mode === "leaving" && "z-1 opacity-100",
        mode === "hidden" && "z-0 opacity-0",
      )}
    >
      <Recording player={player} sizes={DEVICE_SIZES.single} />
    </div>
  );
}

/** Which screen shows and which one it is fading in over: set in the render the step changes, so no frame shows the incoming screen alone. */
function useCrossFade(shownIndex: number) {
  const [fade, setFade] = useState<{ shown: number; leaving: number | null }>({
    shown: shownIndex,
    leaving: null,
  });
  if (fade.shown !== shownIndex)
    setFade({ shown: shownIndex, leaving: fade.shown });
  useEffect(() => {
    if (fade.leaving === null) return;
    const done = window.setTimeout(
      () => setFade((now) => ({ ...now, leaving: null })),
      FADE_MS,
    );
    return () => window.clearTimeout(done);
  }, [fade]);
  return (index: number): LayerMode =>
    index === shownIndex
      ? "shown"
      : index === fade.leaving
        ? "leaving"
        : "hidden";
}

/** The sticky iPhone from 744: one frame, the five steps' screens cross-fading in it, one control for the screen shown. */
function StepDevice({ active, engaged }: { active: number; engaged: boolean }) {
  const shownClip = STEP_CLIPS[active];
  const modeOf = useCrossFade(active);
  const [layers, setLayers] = useState<(LayerState | null)[]>(() =>
    STEP_CLIPS.map(() => null),
  );
  const report = useCallback((index: number, state: LayerState) => {
    setLayers((now) => {
      const prev = now[index];
      if (prev && prev.phase === state.phase && prev.press === state.press)
        return now;
      const next = [...now];
      next[index] = state;
      return next;
    });
  }, []);
  const current = layers[active];
  const screenRef = useRef<HTMLDivElement | null>(null);
  const recorded = shownClip.stage === "recording" && shownClip.id !== null;
  const control: Player | null =
    recorded && current
      ? {
          clip: shownClip,
          recorded,
          phase: current.phase,
          screenRef,
          press: current.press,
          shown: true,
        }
      : null;
  return (
    <DeviceFrame
      kind="iphone"
      size="single"
      control={control ? <RecordingControl player={control} /> : null}
      holdControl
    >
      <div
        data-step-screens=""
        data-showing={shownClip.id ?? undefined}
        className="absolute inset-0 isolate"
      >
        {STEP_CLIPS.map((clip, index) => (
          <Layer
            key={clip.id ?? clip.alt}
            clip={clip}
            index={index}
            mode={modeOf(index)}
            engaged={engaged}
            report={report}
          />
        ))}
      </div>
    </DeviceFrame>
  );
}

export function HowItWorks() {
  const copy = SECTION_COPY.how;
  const blocks = useRef<(HTMLElement | null)[]>([]);
  const active = useActiveStep(blocks);
  const sticky = useRef<HTMLDivElement>(null);
  const engaged = useEngaged(sticky);
  return (
    <Section id="how-it-works" labelledBy="how-heading">
      <div className="flex flex-col gap-(--ln-header-gap)">
        <SectionHeader {...copy} pattern="centred" titleId="how-heading" />
        <div
          data-grid="how"
          className="ln-grid [--how-step:100svh] min-[744px]:[--how-step:50svh] min-[1180px]:[--how-step:55svh]"
        >
          <ol
            data-track="how-it-works"
            data-steps=""
            style={STEPS_INSET}
            className="col-span-full flex list-none flex-col gap-16 p-0 min-[744px]:col-[1/5] min-[744px]:gap-0 min-[1180px]:col-[1/7]"
          >
            {STEPS.map((step, index) => {
              const clip = STEP_CLIPS[index];
              return (
                <li
                  key={step.title}
                  ref={(el) => {
                    blocks.current[index] = el;
                  }}
                  data-step={index + 1}
                  data-step-clip={clip.id ?? undefined}
                  data-active={index === active && engaged ? "" : undefined}
                  className="flex flex-col min-[744px]:min-h-(--how-step) min-[744px]:justify-center"
                >
                  <Reveal className="relative">
                    <span
                      aria-hidden="true"
                      data-step-marker=""
                      className={clsx(
                        "absolute inset-y-0 -start-6 hidden w-0.5 transition-colors duration-200 ease-standard motion-reduce:transition-none min-[744px]:block",
                        index === active && engaged
                          ? "bg-ln-accent"
                          : "bg-ln-line",
                      )}
                    />
                    <p data-text-edge="" className={ty("eyebrow")}>
                      Step {index + 1}
                    </p>
                    <h3 data-text-edge="" className={clsx(ty("step"), "mt-3")}>
                      {step.title}
                    </h3>
                    <p
                      className={clsx(
                        ty("lead"),
                        MEASURE.step,
                        "mt-3 min-[744px]:mt-4",
                      )}
                    >
                      {step.body}
                    </p>
                  </Reveal>
                  <Reveal
                    media
                    data-step-device=""
                    className="mt-6 flex justify-center min-[744px]:hidden"
                  >
                    <Device clip={clip} size="single" />
                  </Reveal>
                </li>
              );
            })}
          </ol>
          <div
            ref={sticky}
            data-centred=""
            className="hidden items-start justify-center min-[744px]:col-[5/9] min-[744px]:flex min-[1180px]:col-[8/12]"
          >
            <Reveal media className="sticky" style={STICKY}>
              <StepDevice active={active} engaged={engaged} />
            </Reveal>
          </div>
        </div>
      </div>
    </Section>
  );
}
