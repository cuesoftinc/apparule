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
  desktop: { plateau: 240, ramp: 560, x0: 660, x1: 1250 },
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

/** Share of full strength the browser paints at fraction `u` (0 to 1) of a ramp written as `RAMP_STEPS` eased stops: straight lines between the stops, as a CSS gradient draws them. */
export function rampShare(u: number): number {
  const at = Math.min(1, Math.max(0, u)) * RAMP_STEPS;
  const k = Math.min(RAMP_STEPS - 1, Math.floor(at));
  const from = 1 - ease(k / RAMP_STEPS);
  const to = 1 - ease((k + 1) / RAMP_STEPS);
  return from + (to - from) * (at - k);
}

/** Luminance levels a browser adds to a gradient's step per 8 px, on top of the model's: e2e/scrim-step.spec.ts read at most 1.93 beyond it (WebKit, Dark, 1024 and 1440), in Chromium and WebKit, so the bound is 2. */
export const GRADIENT_DITHER_LEVELS = 2;

/** The steepest luminance step per 8 px, up or sideways, of the scrim at `strength` laid over flat white on a stage of this size, drawn as the browser does: the ramp as straight lines between its stops, the scrim colour mixed over white and rounded to whole levels per channel, luminance by the WCAG weights on the encoded values. The painted step is this plus up to `GRADIENT_DITHER_LEVELS`. */
export function scrimStepOverWhite(
  stageWidth: number,
  stageHeight: number,
  strength: number,
  scrim: readonly [number, number, number],
): number {
  const layout = SCRIM_LAYOUTS[scrimBreakpoint(stageWidth)];
  const element = Math.min(
    layout.plateau + layout.ramp + SCRIM_BLEED,
    stageHeight + SCRIM_BLEED,
  );
  const plateau = layout.plateau + SCRIM_BLEED;
  const level = (up: number, left: number): number => {
    const above = up + SCRIM_BLEED;
    const rise =
      above <= plateau ? 1 : rampShare((above - plateau) / (element - plateau));
    const side =
      layout.x0 === null || layout.x1 === null || left <= layout.x0
        ? 1
        : rampShare((left - layout.x0) / (layout.x1 - layout.x0));
    const alpha = strength * rise * side;
    const [r, g, b] = scrim.map((c) => Math.round(255 - alpha * (255 - c)));
    return 0.2126 * r + 0.7152 * g + 0.0722 * b;
  };
  let worst = 0;
  for (let up = 8; up <= stageHeight; up++) {
    worst = Math.max(worst, Math.abs(level(up, 0) - level(up - 8, 0)));
  }
  for (let left = 8; left <= stageWidth; left++) {
    worst = Math.max(worst, Math.abs(level(0, left) - level(0, left - 8)));
  }
  return worst;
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

/** Layers of the caption's text halo: the scrim colour at `alpha` percent, blurred `blur` px, dropped straight behind the glyphs so white text keeps its ground without a heavier scrim. */
export const CAPTION_HALO_LAYERS: readonly (readonly [number, number])[] = [
  [3, 70],
  [3, 70],
  [3, 70],
  [10, 50],
];

/** The halo as a `text-shadow` value. */
export function captionHalo(): string {
  return CAPTION_HALO_LAYERS.map(
    ([blur, alpha]) =>
      `0 0 ${blur}px color-mix(in srgb, var(--ap-scrim) ${alpha}%, transparent)`,
  ).join(", ");
}

/** Strength (0 to 1) of each event's scrim: the least that holds every glyph pixel of the caption at 4.5 to 1 (date line) and 3 to 1 (name), with the text halo on, at 390, 744, 834, 1024 and 1440, in Light and Dark, in Chromium and WebKit, over the three scroll positions it is fully shown at, plus 0.03 for the gradient's dither (0.05 where no scrim is needed); measured in the render by e2e/caption-glyph-contrast.spec.ts, which also fails in WebKit, the engine that needs the most, when 0.07 less still passes. */
export const CAPTION_SCRIM_STRENGTH: Readonly<Record<string, number>> = {
  egbaliganza: 0.27,
  "woven-threads": 0.45,
  "ibadan-urban-fashion-week": 0.05,
  "the-week-of-fashion-south-africa": 0.54,
  "epic-fashion-week": 0.48,
  "uyo-fashion-week": 0.55,
  mafest: 0.26,
  "coal-city-fashion-experience": 0.55,
  "africa-fashion-up": 0.05,
  "africa-fashion-week-london": 0.05,
  "african-fashion-week-toronto": 0.05,
  "the-lagos-bridal-show": 0.42,
  "lagos-fashion-week": 0.44,
  "nigeria-fashion-week": 0.16,
  "fashion-fables-runway-africa": 0.05,
  "south-african-fashion-week": 0.05,
  "gtco-fashion-weekend": 0.05,
  "runway-coterie": 0.27,
  affest: 0.46,
  kafart: 0.57,
  "soweto-fashion-week": 0.05,
  "africa-fashion-week-nigeria": 0.39,
  "edo-carnival": 0.18,
  "dakar-fashion-week": 0.47,
  "accra-fashion-week": 0.38,
  "african-fashion-week-miami": 0.39,
};

export const SCRIM_FALLBACK_STRENGTH = 0.6;

export function captionScrimStrength(slug: string): number {
  return CAPTION_SCRIM_STRENGTH[slug] ?? SCRIM_FALLBACK_STRENGTH;
}
