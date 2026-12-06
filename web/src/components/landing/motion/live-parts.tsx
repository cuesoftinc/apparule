"use client";

import clsx from "clsx";
import { createContext, useContext, type CSSProperties } from "react";
import { PhoneScreen } from "../PhoneScreen";
import type { PhoneScreen as PhoneScreenName } from "../landing-pictures";
import backgrounds from "./live-bg.json";
import rects from "./live-rects.json";

// Building blocks of a live phone screen. Everything is placed in percent of
// the phone picture, so it follows the picture at any width. The stories
// play over the real screen picture; a patch hides the part of the picture
// it replaces and shows nothing the picture does not already say.
export type Box = readonly [x: number, y: number, w: number, h: number];
type Vars = Record<string, string | number>;
const vars = (o: Vars) => o as CSSProperties;

export interface LiveScreenContext {
  screen: PhoneScreenName;
  sizes: string;
}
export const LiveContext = createContext<LiveScreenContext | null>(null);

type RectKey = keyof typeof rects;

export function boxVars([x, y, w, h]: Box): Vars {
  return { "--x": x, "--y": y, "--w": w, "--h": h };
}
const centreVars = (cx: number, cy: number, d: number): Vars => ({
  "--cx": cx,
  "--cy": cy,
  "--d": d,
});
/** animation-name list for the story keyframes, e.g. anim("op", 3) */
export const anim = (
  ...names: (string | [string, number])[]
): CSSProperties => ({
  animationName: names
    .map((n) => (typeof n === "string" ? n : `lp-${n[0]}-${n[1]}`))
    .join(", "),
});

function patchVars(key: RectKey): Vars {
  const [light, dark] = backgrounds[key as keyof typeof backgrounds] ?? [
    "#ffffff",
    "#252b3b",
  ];
  return {
    ...boxVars(rects[key] as unknown as Box),
    "--bgl": light,
    "--bgd": dark,
  };
}

/** A rectangle that hides what the picture shows there. */
export function Patch({
  at,
  className,
  style,
  children,
}: {
  at: RectKey;
  className?: string;
  style?: CSSProperties;
  children?: React.ReactNode;
}) {
  return (
    <div
      className={clsx("lp-a lp-bg", className)}
      style={{ ...patchVars(at), ...style } as CSSProperties}
    >
      {children}
    </div>
  );
}

interface CountProps {
  at: RectKey;
  /** the value it counts up to: whole part, tenths digit, unit text */
  whole: number;
  tenth?: number;
  unit?: string;
  /** a whole number with no decimal point */
  integer?: boolean;
  /** slot in the story (0.3 s + 0.6 s each) */
  slot: number;
  /** from this value (a tick) instead of from empty */
  from?: { whole: number; tenth: number };
  tone?: "value" | "number" | "media";
  size?: number;
}

/** A value that counts up (or ticks) inside a patch, with a skeleton bar before. */
export function Count({
  at,
  whole,
  tenth = 0,
  unit = "",
  integer,
  slot,
  from,
  tone = "value",
  size = 3.6,
}: CountProps) {
  return (
    <Patch
      at={at}
      className="lp-count"
      style={vars({ "--fs": size }) as CSSProperties}
    >
      <i
        data-tone={tone}
        hidden={Boolean(from)}
        className="lp-sk lp-anim"
        style={anim(["hd", slot])}
      />
      <span
        data-tone={tone}
        className={clsx("lp-n lp-anim", integer && "lp-int")}
        style={
          {
            ...anim([from ? "tk" : "up", slot]),
            "--ti": whole,
            "--tt": tenth,
            "--fi": from?.whole ?? 0,
            "--ft": from?.tenth ?? 0,
            "--u": JSON.stringify(unit),
          } as CSSProperties
        }
      />
    </Patch>
  );
}

const TICK = "M5 12.5l4.5 4.5L19 7.5";

/** A tick that pops in and draws itself. */
export function Tick({
  cx,
  cy,
  d,
  slot,
  badge,
  tone = "fits",
}: {
  cx: number;
  cy: number;
  d: number;
  slot: number;
  /** draw a filled disc behind it */
  badge?: boolean;
  tone?: "fits" | "accent" | "onAccent";
}) {
  return (
    <span
      data-tone={tone}
      data-badge={badge || undefined}
      className="lp-c lp-tick lp-anim"
      style={{ ...vars(centreVars(cx, cy, d)), ...anim(["sc", slot]) }}
    >
      <svg viewBox="0 0 24 24" aria-hidden="true">
        <path
          d={TICK}
          pathLength={1}
          className="lp-anim"
          style={anim(["dr", slot])}
        />
      </svg>
    </span>
  );
}

/** A finger tap: a soft disc that presses down. */
export function Tap({
  cx,
  cy,
  slot,
}: {
  cx: number;
  cy: number;
  slot: number;
}) {
  return (
    <i
      className="lp-c lp-tap lp-anim"
      style={{ ...vars(centreVars(cx, cy, 7.5)), ...anim(["tp", slot]) }}
    />
  );
}

/** A press ripple spreading inside a button (or any rounded rectangle). */
export function Ripple({
  box,
  radius,
  slot,
  tone = "light",
}: {
  box: Box;
  radius: number;
  slot: number;
  tone?: "light" | "accent";
}) {
  return (
    <div
      data-tone={tone}
      className="lp-a lp-rip"
      style={{ ...vars(boxVars(box)), "--r": `${radius}cqw` } as CSSProperties}
    >
      <i className="lp-anim" style={anim(["rp", slot])} />
    </div>
  );
}

/** A ring that expands and fades around a circle, over and over. */
export function Ring({
  cx,
  cy,
  d,
  delay = 0,
  tone = "accent",
}: {
  cx: number;
  cy: number;
  d: number;
  delay?: number;
  tone?: "accent" | "fits" | "warn";
}) {
  return (
    <span
      className="lp-c lp-deco"
      style={vars(centreVars(cx, cy, d)) as CSSProperties}
    >
      <i
        data-tone={tone}
        className="lp-ring"
        style={{ animationDelay: `${delay}s` }}
      />
    </span>
  );
}

const HEART =
  "M12 21.35l-1.45-1.32C5.4 15.36 2 12.28 2 8.5 2 5.42 4.42 3 7.5 3c1.74 0 3.41.81 4.5 2.09C13.09 3.81 14.76 3 16.5 3 19.58 3 22 5.42 22 8.5c0 3.78-3.4 6.86-8.55 11.54L12 21.35z";
const CONFETTI = ["heart", "accent", "gold", "fits"] as const;

/** A heart that pops with a burst of confetti. */
export function Burst({
  cx,
  cy,
  d,
  slot,
  reach = 11,
  pieces = 8,
  heart = true,
  stay = false,
}: {
  cx: number;
  cy: number;
  d: number;
  slot: number;
  reach?: number;
  pieces?: number;
  heart?: boolean;
  /** the heart stays until the story resets */
  stay?: boolean;
}) {
  return (
    <span
      className="lp-c lp-deco"
      style={vars(centreVars(cx, cy, d)) as CSSProperties}
    >
      {heart ? (
        <svg
          viewBox="0 0 24 24"
          className="lp-heart lp-anim"
          style={anim([stay ? "sc" : "hp", slot])}
          aria-hidden="true"
        >
          <path d={HEART} />
        </svg>
      ) : null}
      {Array.from({ length: pieces }, (_, i) => {
        const a = (i / pieces) * Math.PI * 2 - Math.PI / 2;
        const r = reach * (i % 2 ? 0.78 : 1);
        return (
          <i
            key={i}
            data-confetti={CONFETTI[i % CONFETTI.length]}
            data-bar={i % 3 === 0 || undefined}
            className="lp-spark lp-anim"
            style={
              {
                ...anim(["sp", slot]),
                "--dx": `${(Math.cos(a) * r).toFixed(2)}cqw`,
                "--dy": `${(Math.sin(a) * r).toFixed(2)}cqw`,
                rotate: `${i * 47}deg`,
              } as CSSProperties
            }
          />
        );
      })}
    </span>
  );
}

/** The same phone picture, cropped to a box that moves on its own. */
export function Crop({
  box,
  name,
  className,
  style,
  radius,
}: {
  box: Box;
  /** animation names for the cropped layer */
  name?: CSSProperties["animationName"];
  className?: string;
  style?: CSSProperties;
  /** corner radius of the box in percent of the phone width */
  radius?: number;
}) {
  const ctx = useContext(LiveContext);
  if (!ctx) return null;
  return (
    <div
      className={clsx("lp-a lp-win", className)}
      style={
        {
          ...boxVars(box),
          ...(radius ? { borderRadius: `${radius}cqw` } : null),
          ...style,
        } as CSSProperties
      }
    >
      <div
        className="lp-slide lp-anim"
        style={name ? { animationName: name } : undefined}
      >
        <PhoneScreen
          screen={ctx.screen}
          alt=""
          sizes={ctx.sizes}
          className="lp-dup"
        />
      </div>
    </div>
  );
}

/** A window onto another phone picture (the next reel). */
export function Cover({
  box,
  screen,
  offset,
  name,
}: {
  box: Box;
  screen: PhoneScreenName;
  /** the picture's width and left/top offset inside the window, in percent of the window */
  offset: { w: number; x: number; y: number };
  name: CSSProperties["animationName"];
}) {
  const ctx = useContext(LiveContext);
  if (!ctx) return null;
  return (
    <div
      className="lp-a lp-win lp-soft"
      style={
        {
          ...boxVars(box),
          "--iw": offset.w,
          "--ix": offset.x,
          "--iy": offset.y,
        } as CSSProperties
      }
    >
      <div className="lp-slide lp-anim" style={{ animationName: name }}>
        <PhoneScreen
          screen={screen}
          alt=""
          sizes={ctx.sizes}
          className="lp-cover"
        />
      </div>
    </div>
  );
}

/** A band of light that sweeps across a button. */
export function Shine({
  box,
  radius,
  slot,
}: {
  box: Box;
  radius: number;
  slot: number;
}) {
  return (
    <div
      className="lp-a lp-shine"
      style={{ ...vars(boxVars(box)), "--r": `${radius}cqw` } as CSSProperties}
    >
      <i className="lp-anim" style={anim(["sw", slot])} />
    </div>
  );
}
