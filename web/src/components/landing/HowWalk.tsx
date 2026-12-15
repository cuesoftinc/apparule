"use client";

import { useEffect, useRef, useState } from "react";
import clsx from "clsx";
import { tNow } from "@/i18n/marker";
import { CLIP_THEMES, CLIPS, clipFile, type Clip } from "./landing-clips";
import { SECTION_COPY, STEPS } from "./landing-content";
import { ty } from "./landing-type";
import { CaptureScreen } from "./device/CaptureScreen";
import { DeviceFrame, FRAME, SCREEN } from "./device/DeviceFrame";
import { PICTURE_CROP } from "./device/Recording";
import { SplitWords } from "./motion/SplitWords";
import { OBJECT_FILES } from "./object-files";
import { objectSrcSet } from "./small-variants";
import { ease } from "./motion/useScrub";
import { motionMode } from "./motion/env";
import { stableViewportHeight } from "./motion/viewport";
import { scrollLag, subscribeScroll } from "./motion/scroll-loop";
import "./motion/how-walk.css";
import { landingAsset } from "@/lib/public-asset";

// How It Works, pinned (the Apple-style walk-through): the stage holds for
// five steps while the scroll plays them one after another, each with its real
// app screen in the phone, one step at a time, and a tailoring object flying
// through with the first and third steps. Positions are in svh of scroll from
// the moment the stage pins (negative: still arriving); every move is one
// power2.inOut segment of that scroll, so it runs backwards going up. Reduce
// Motion shows the step cards instead (HowSteps).
const STEP_AT = 80;
const STEP_LEN = 100;
/** Scroll position, in svh from the pin, where the first phone turns from the front photo to the side photo. */
const SIDE_AT = STEP_AT + 56;
const SHOTS: readonly Clip[] = [
  CLIPS.capture,
  CLIPS.measurements,
  CLIPS.body,
  CLIPS["try-on"],
  CLIPS.request,
];
/** The two clay objects of the walk: each flies through with one step (the camera with the first photos, the lens with the 3D body). */
const OBJECTS_AT = [
  { kind: "how-camera", step: 0, x: 7, y: -10, r: 40 },
  { kind: "how-lens", step: 2, x: -9, y: 10, r: -35 },
] as const;

export const WALK_TRACK_SVH = 640;

const seg = (u: number, from: number, to: number) =>
  ease((u - from) / (to - from));

interface Pose {
  o?: number;
  x?: number;
  y?: number;
  r?: number;
  s?: number;
}

function put(el: HTMLElement | null, pose: Pose) {
  if (!el) return;
  const { o = 1, x = 0, y = 0, r = 0, s = 1 } = pose;
  el.style.opacity = o.toFixed(3);
  el.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0) rotate(${r.toFixed(2)}deg) scale(${s.toFixed(3)})`;
  // a step that is not showing is out of the tab order and the reading order
  if (el.dataset.walk === "step") el.inert = o < 0.05;
}

export function HowWalk() {
  const track = useRef<HTMLDivElement>(null);
  // the pictures are fetched once the walk is within 60% of a screen of the window
  const [near, setNear] = useState(false);
  const head = useRef<HTMLDivElement>(null);
  const fill = useRef<HTMLElement>(null);
  const rail = useRef<HTMLDivElement>(null);
  const steps = useRef<(HTMLLIElement | null)[]>([]);
  const phone = useRef<HTMLDivElement>(null);
  const shots = useRef<(HTMLElement | null)[]>([]);
  const objects = useRef<(HTMLElement | null)[]>([]);

  useEffect(() => {
    const trackEl = track.current;
    if (!trackEl) return;
    if (typeof IntersectionObserver !== "function") {
      queueMicrotask(() => setNear(true));
      return;
    }
    const seen = new IntersectionObserver(
      ([entry]) => {
        if (!entry.isIntersecting) return;
        setNear(true);
        seen.disconnect();
      },
      { rootMargin: "60% 0px 60% 0px" },
    );
    seen.observe(trackEl);
    return () => seen.disconnect();
  }, []);

  useEffect(() => {
    const trackEl = track.current;
    if (!trackEl || motionMode() !== "on") return;
    const write = () => {
      const vh = stableViewportHeight() / 100;
      const vw = window.innerWidth / 100;
      // the eased scroll: the walk glides with the page instead of jumping with each scroll step
      const u = -(trackEl.getBoundingClientRect().top + scrollLag()) / vh;
      const arrive = seg(u, -95, -15);
      const lift = seg(u, 28, 56);
      put(head.current, {
        o: arrive * (1 - lift),
        y: vh * (24 * (1 - arrive) - 16 * lift),
        s: 0.96 + 0.04 * arrive - 0.04 * lift,
      });
      const phoneIn = seg(u, 44, 88);
      const phoneOut = seg(u, 536, 620);
      put(phone.current, {
        o: phoneIn * (1 - phoneOut),
        y: vh * (62 * (1 - phoneIn) - 40 * phoneOut),
        s: 0.84 + 0.16 * phoneIn - 0.1 * phoneOut,
      });
      const railIn = seg(u, 56, 84) * (1 - seg(u, 520, 560));
      if (rail.current) rail.current.style.opacity = railIn.toFixed(3);
      if (fill.current)
        fill.current.style.transform = `scaleY(${seg(u, STEP_AT, STEP_AT + 5 * STEP_LEN - 8).toFixed(3)})`;
      STEPS.forEach((_, i) => {
        const a = STEP_AT + i * STEP_LEN;
        const b = a + STEP_LEN;
        const last = i === STEPS.length - 1;
        const arrives = seg(u, a + 4, a + 22);
        const leaves = last ? seg(u, 536, 580) : seg(u, b - 20, b - 6);
        put(steps.current[i], {
          o: arrives * (1 - leaves),
          y: vh * (9 * (1 - arrives) - 8 * leaves),
        });
        const shotIn = i === 0 ? seg(u, 50, 88) : seg(u, a + 4, a + 18);
        // the next screen fades in over this one, which leaves only once it is covered: the phone never shows an empty screen
        const shotOut = last ? 0 : seg(u, b + 18, b + 20);
        const shot = shots.current[i];
        if (shot) {
          if (i === 0) {
            const pose = u >= SIDE_AT ? "side" : "front";
            if (shot.dataset.pose !== pose) {
              shot.dataset.pose = pose;
              shot
                .querySelectorAll<HTMLElement>("[data-cap]")
                .forEach((screen) => {
                  screen.inert = screen.dataset.cap !== pose;
                });
            }
          }
          shot.style.opacity = (shotIn * (1 - shotOut)).toFixed(3);
          shot.style.transform = `scale(${(1 + 0.06 * (1 - shotIn) - 0.03 * shotOut).toFixed(3)})`;
        }
      });
      OBJECTS_AT.forEach((item, k) => {
        const from = item;
        const oa = STEP_AT + item.step * STEP_LEN - 10;
        const ob = oa + STEP_LEN + 18;
        const flyIn = seg(u, oa, oa + 34);
        const flyOut = seg(u, ob - 30, ob + 6);
        put(objects.current[k], {
          o: flyIn * (1 - flyOut),
          x: vw * (from.x * (1 - flyIn) - from.x * 0.8 * flyOut),
          y: vh * (from.y * (1 - flyIn) - from.y * 1.6 * flyOut),
          r: from.r * (1 - flyIn) - from.r * 0.7 * flyOut,
          s: 0.55 + 0.45 * flyIn - 0.3 * flyOut,
        });
      });
    };
    write();
    let stop: (() => void) | null = null;
    const seen = new IntersectionObserver(
      ([entry]) => {
        if (entry.isIntersecting && !stop) stop = subscribeScroll(write);
        else if (!entry.isIntersecting && stop) {
          stop();
          stop = null;
          write();
        }
      },
      { rootMargin: "100% 0px 100% 0px" },
    );
    seen.observe(trackEl);
    return () => {
      seen.disconnect();
      stop?.();
    };
  }, []);

  const copy = SECTION_COPY.how;
  return (
    <div
      ref={track}
      data-track="how-it-works"
      className="hw-track still:hidden"
      style={{ height: `${WALK_TRACK_SVH}lvh` }}
    >
      <div data-stage="how-it-works" className="hw-stage">
        <div ref={head} className="hw-head" data-walk="head">
          <p className={ty("eyebrow")}>{copy.eyebrow}</p>
          <h2
            id="how-heading"
            className={clsx(ty("section"), "mt-4 max-w-[15ch] text-balance")}
          >
            <SplitWords text={copy.title} />
          </h2>
          <p className={clsx(ty("lead"), "mt-5 max-w-[44ch]")}>
            {copy.subtitle}
          </p>
        </div>
        <div ref={rail} className="hw-rail" aria-hidden="true">
          <i ref={fill} />
        </div>
        <ol className="hw-steps m-0 list-none p-0">
          {STEPS.map((step, i) => (
            <li
              key={step.title}
              ref={(node) => {
                steps.current[i] = node;
              }}
              data-walk="step"
              data-i={i}
              className="hw-step"
            >
              <p className={ty("eyebrow")}>{tNow("Step {n}", { n: i + 1 })}</p>
              <h3
                className={clsx(
                  ty("section"),
                  "mt-3 max-w-[12ch] text-balance",
                )}
              >
                {step.title}
              </h3>
              <p className={clsx(ty("lead"), "mt-4 max-w-[26ch]")}>
                {step.body}
              </p>
            </li>
          ))}
        </ol>
        <div ref={phone} className="hw-phone" data-walk="phone">
          <DeviceFrame kind="iphone" size="fluid">
            <div className="hw-shots">
              {SHOTS.map((clip, i) => (
                <div
                  key={clip.alt}
                  ref={(node) => {
                    shots.current[i] = node;
                  }}
                >
                  {clip.id === "capture" ? (
                    <>
                      <CaptureScreen pose="front" load={near} />
                      <CaptureScreen pose="side" load={near} />
                    </>
                  ) : (
                    <>
                      {CLIP_THEMES.map((theme) => (
                        <div
                          key={theme}
                          data-ln-theme={theme}
                          className="absolute inset-0"
                        >
                          {clip.stage === "picture" && clip.picture ? (
                            // eslint-disable-next-line @next/next/no-img-element -- a static picture of the screen
                            <img
                              src={
                                near
                                  ? landingAsset(
                                      `/landing/phone-${clip.picture}-${theme}.w822.webp`,
                                    )
                                  : undefined
                              }
                              width={FRAME.width}
                              height={FRAME.height}
                              alt={clip.alt}
                              decoding="async"
                              draggable={false}
                              style={{
                                ...PICTURE_CROP,
                                width: `${(FRAME.width / SCREEN.width) * 100}%`,
                              }}
                            />
                          ) : clip.id ? (
                            // eslint-disable-next-line @next/next/no-img-element -- A1's last frame
                            <img
                              src={
                                near
                                  ? clipFile(clip.id, theme, "last")
                                  : undefined
                              }
                              width={704}
                              height={1530}
                              alt={clip.alt}
                              decoding="async"
                              draggable={false}
                              className="absolute inset-0 block size-full object-cover"
                            />
                          ) : null}
                        </div>
                      ))}
                    </>
                  )}
                </div>
              ))}
            </div>
          </DeviceFrame>
        </div>
        {OBJECTS_AT.map(({ kind }, i) => (
          <div
            key={kind}
            ref={(node) => {
              objects.current[i] = node;
            }}
            data-i={i}
            className="hw-obj"
            aria-hidden="true"
          >
            {/* eslint-disable-next-line @next/next/no-img-element -- a small static cut-out */}
            <img
              src={
                near ? landingAsset(`/landing/objects/${kind}.webp`) : undefined
              }
              srcSet={near ? objectSrcSet(kind) : undefined}
              sizes="18vw"
              alt=""
              width={OBJECT_FILES[kind][0]}
              height={OBJECT_FILES[kind][1]}
              decoding="async"
              draggable={false}
              className="block h-auto w-full"
              style={{
                filter: "drop-shadow(0 1.2vw 1.4vw rgb(60 40 20 / 0.24))",
              }}
            />
          </div>
        ))}
      </div>
    </div>
  );
}
