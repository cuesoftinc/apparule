// The stage caption's scrim: a soft bottom gradient laid on the picture under the walker, so white text holds 4.5 to 1 without a plate behind it.
export type ScrimBreakpoint = "phone" | "tablet" | "desktop";

/** Shape of the scrim per layout (phone under 744 px, tablet to 1023 px, desktop from 1024 px): it holds full strength up to `plateau` px above the stage's floor edge (just over the tallest caption), then eases to nothing over `ramp` px, or to the stage's top if that is nearer. From desktop it also eases out sideways between `x0` and `x1` (px from the stage's left edge). The ramp is long because a smoothstep's steepest slope is 1.5 times its mean, and the steepest step per 8 px must stay a few levels. */
export interface ScrimLayout {
  plateau: number;
  ramp: number;
  x0: number | null;
  x1: number | null;
}

export const SCRIM_LAYOUTS: Readonly<Record<ScrimBreakpoint, ScrimLayout>> = {
  phone: { plateau: 142, ramp: 560, x0: null, x1: null },
  tablet: { plateau: 152, ramp: 560, x0: null, x1: null },
  desktop: { plateau: 200, ramp: 560, x0: 660, x1: 1250 },
};

/** px the scrim runs below the stage's floor edge, so a caption riding up on the scroll never lifts its strong end off the edge. */
export const SCRIM_BLEED = 40;
const RAMP_STEPS = 14;

export function scrimBreakpoint(stageWidth: number): ScrimBreakpoint {
  if (stageWidth >= 1024) return "desktop";
  return stageWidth >= 744 ? "tablet" : "phone";
}

function ease(u: number): number {
  const t = Math.min(1, Math.max(0, u));
  return t * t * (3 - 2 * t);
}

/** Share (0 to 1) of full strength at `up` px above the stage's floor edge and `left` px from its left edge. */
export function scrimShape(
  layout: ScrimLayout,
  stageHeight: number,
  up: number,
  left: number,
): number {
  const end = Math.min(layout.plateau + layout.ramp, stageHeight);
  const rise =
    up <= layout.plateau
      ? 1
      : 1 - ease((up - layout.plateau) / Math.max(1, end - layout.plateau));
  if (layout.x0 === null || layout.x1 === null || left <= layout.x0) {
    return rise;
  }
  return rise * (1 - ease((left - layout.x0) / (layout.x1 - layout.x0)));
}

/** Alpha of the scrim colour at a point of the stage. */
export function scrimAlpha(
  strength: number,
  stageWidth: number,
  stageHeight: number,
  up: number,
  left: number,
): number {
  return (
    strength *
    scrimShape(
      SCRIM_LAYOUTS[scrimBreakpoint(stageWidth)],
      stageHeight,
      up,
      left,
    )
  );
}

function colour(factor: number): string {
  return `color-mix(in srgb, var(--ap-scrim) calc(var(--scrim-a) * ${(factor * 100).toFixed(2)}%), transparent)`;
}

/** The vertical ramp as eased stops for an element that starts `SCRIM_BLEED` px below the stage's floor edge, whose `--scrim-p` is the plateau and whose `--scrim-a` is the event's strength; each stop is the share `1 - ease(u)` of it. */
export function scrimGradient(): string {
  const plateau = `calc(var(--scrim-p) + ${SCRIM_BLEED}px)`;
  const stops = [`${colour(1)} 0`, `${colour(1)} ${plateau}`];
  for (let k = 1; k <= RAMP_STEPS; k++) {
    const u = k / RAMP_STEPS;
    stops.push(
      `${colour(1 - ease(u))} calc(${plateau} + (100% - ${plateau}) * ${u.toFixed(4)})`,
    );
  }
  return `linear-gradient(to top, ${stops.join(", ")})`;
}

/** The sideways ease-out as a mask; `--scrim-x0` and `--scrim-x1` sit far off the stage below desktop, which leaves the mask solid. */
export function scrimMask(): string {
  const stops = ["#000 0", "#000 var(--scrim-x0)"];
  for (let k = 1; k <= RAMP_STEPS; k++) {
    const u = k / RAMP_STEPS;
    stops.push(
      `rgb(0 0 0 / ${(1 - ease(u)).toFixed(4)}) calc(var(--scrim-x0) + (var(--scrim-x1) - var(--scrim-x0)) * ${u.toFixed(4)})`,
    );
  }
  return `linear-gradient(to right, ${stops.join(", ")})`;
}

/** Strength (0 to 1) of each event's scrim: the least that holds white text at 4.5 to 1 on the worst 2% of pixels under its caption at every width, measured on the stills (data/caption-scrim.test.ts re-derives it). */
export const CAPTION_SCRIM_STRENGTH: Readonly<Record<string, number>> = {
  egbaliganza: 0.5,
  "woven-threads": 0.53,
  "ibadan-urban-fashion-week": 0.12,
  "the-week-of-fashion-south-africa": 0.63,
  "epic-fashion-week": 0.54,
  "uyo-fashion-week": 0.62,
  mafest: 0.34,
  "coal-city-fashion-experience": 0.63,
  "africa-fashion-up": 0.12,
  "africa-fashion-week-london": 0.12,
  "african-fashion-week-toronto": 0.32,
  "the-lagos-bridal-show": 0.5,
  "lagos-fashion-week": 0.52,
  "nigeria-fashion-week": 0.45,
  "fashion-fables-runway-africa": 0.12,
  "south-african-fashion-week": 0.15,
  "gtco-fashion-weekend": 0.25,
  "runway-coterie": 0.47,
  affest: 0.51,
  kafart: 0.62,
  "soweto-fashion-week": 0.12,
  "africa-fashion-week-nigeria": 0.6,
  "edo-carnival": 0.39,
  "dakar-fashion-week": 0.55,
  "accra-fashion-week": 0.6,
  "african-fashion-week-miami": 0.47,
};

export const SCRIM_FALLBACK_STRENGTH = 0.6;

export function captionScrimStrength(slug: string): number {
  return CAPTION_SCRIM_STRENGTH[slug] ?? SCRIM_FALLBACK_STRENGTH;
}
