import clsx from "clsx";

// Type roles of the landing, Phone, Tablet and Desktop (R127: weights 600 on
// headings and buttons, display line height 1.05 from 40 px up, the hero at
// 42, 60, 72 and 80 px and section headings at 32, 44 and 56 px as Apple's
// hero and section titles, tracking -0.022 to -0.025em). Tablet sits between. A role carries no text colour: `ty`
// adds the role's own ink or the one the caller names, so an element never
// holds two text-colour utilities.
export const TYPE = {
  eyebrow: "font-ln-body text-[12px] leading-4 font-semibold tracking-[0.02em]",
  hero: "font-ln-display font-semibold tracking-[-0.025em] text-[42px] leading-[44px] min-[744px]:text-[60px] min-[744px]:leading-[63px] lg:text-[72px] lg:leading-[76px] min-[1380px]:text-[80px] min-[1380px]:leading-[84px]",
  section:
    "font-ln-display font-semibold tracking-[-0.022em] text-[32px] leading-[35px] min-[744px]:text-[44px] min-[744px]:leading-[47px] lg:text-[56px] lg:leading-[60px]",
  /** A row of the Menu sheet: a list item, not a page heading. */
  menuRow:
    "font-ln-display font-semibold tracking-[-0.01em] text-[26px] leading-8 min-[744px]:text-[34px] min-[744px]:leading-10 min-[744px]:tracking-[-0.015em] lg:text-[40px] lg:leading-[46px] lg:tracking-[-0.02em]",
  lead: "font-ln-body font-normal text-[16px] leading-[24px] min-[744px]:text-[19px] min-[744px]:leading-[28px] lg:text-[21px] lg:leading-[31px]",
  heading:
    "font-ln-display font-semibold tracking-[-0.005em] text-[18px] leading-[22px]",
  body: "font-ln-body font-normal text-[14px] leading-[21px]",
  bodyPrimary: "font-ln-body font-normal text-[14px] leading-[21px]",
  bodyStrong: "font-ln-body font-semibold text-[14px] leading-5",
  caption: "font-ln-body font-normal text-[12px] leading-4",
  captionPrimary: "font-ln-body font-normal text-[12px] leading-4",
  label: "font-ln-body font-semibold text-[12px] leading-4",
  button: "font-ln-body font-semibold text-[15px] leading-5",
  code: "font-ln-mono font-normal text-[13px] leading-5",
  name: "font-ln-display font-semibold text-[14px] leading-5",
  price:
    "font-ln-display font-semibold text-base leading-5 [font-variant-numeric:tabular-nums]",
  count:
    "font-ln-display font-medium text-[14px] leading-5 text-center [font-variant-numeric:tabular-nums]",
  money: "font-ln-display font-medium text-[18px] leading-[22px]",
} as const;

// The landing's text colours (Figma text variables), one utility each.
export const INK = {
  text: "text-ln-text",
  text2: "text-ln-text-2",
  accent: "text-ln-accent-pressed",
  fits: "text-ln-fits",
  onAccent: "text-ln-on-accent",
  onMedia: "text-ln-on-media",
  onMedia88: "text-ln-on-media/88",
} as const;

export type TypeRole = keyof typeof TYPE;
export type Ink = (typeof INK)[keyof typeof INK];

// The ink each role is drawn in unless the caller names another; the Button
// role takes its colour from its variant.
const ROLE_INK: Record<TypeRole, Ink | null> = {
  eyebrow: INK.accent,
  hero: INK.text,
  section: INK.text,
  menuRow: INK.text,
  lead: INK.text2,
  heading: INK.text,
  body: INK.text2,
  bodyPrimary: INK.text,
  bodyStrong: INK.text,
  caption: INK.text2,
  captionPrimary: INK.text,
  label: INK.text,
  button: null,
  code: INK.text,
  name: INK.text,
  price: INK.text,
  count: INK.text,
  money: INK.text,
};

/** A type role with exactly one text colour: the role's own ink, or `ink` when given. */
export function ty(role: TypeRole, ink?: Ink): string {
  return clsx(TYPE[role], ink ?? ROLE_INK[role]);
}

// Keyboard focus ring, in the landing's accent.
export const FOCUS =
  "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ln-accent";

// Shared transition on every hover, press and focus change (one easing);
// switched off for Reduce Motion.
export const MOTION =
  "transition-[background-color,color,transform,box-shadow] duration-200 ease-standard motion-reduce:transition-none";

/** Reading widths: leads 640 (centred headers 760, the hero 560), body 62ch. */
export const MEASURE = {
  lead: "max-w-[640px]",
  centred: "max-w-[760px]",
  hero: "max-w-[560px]",
  body: "max-w-[62ch]",
} as const;

// The interaction states of every control, one per kind. Each pairs with
// MOTION, FOCUS and the pointer cursor (CONTROL).
export const STATE = {
  /** Accent fill: accent-pressed on hover; accent-pressed under the pressed overlay on press. */
  primary:
    "bg-ln-accent text-ln-on-accent hover:bg-ln-accent-pressed active:bg-ln-accent-pressed ln-press-overlay",
  /** Raised fill: the hairline colour on hover; the hairline under the pressed overlay on press. */
  secondary:
    "bg-ln-raised text-ln-text hover:bg-ln-line active:bg-ln-line ln-press-overlay",
  /** Ghost button and text link: the hover fill, then the pressed fill. */
  ghost: "hover:bg-ln-hover active:bg-ln-pressed",
  /** Nav and footer links: the accent tint and accent-pressed ink, then the hairline fill. */
  link: "hover:bg-ln-accent-tint hover:text-ln-accent-pressed active:bg-ln-line",
  /** Device and video controls, Menu and Close: the raised fill under the hover, then the pressed overlay. */
  control: "bg-ln-raised ln-hover-overlay ln-press-overlay",
} as const;

/**
 * Link text on its column edge: a negative start margin of the control's own
 * padding, so the text sits on the column line and the hover fill reaches out
 * past it.
 */
export const EDGE = {
  button: "-ms-4 min-[744px]:-ms-5",
  buttonStacked: "max-[744px]:-ms-4 min-[744px]:max-[1180px]:-ms-5",
  link: "-mx-2",
} as const;

/** Every control: the pointer, the transition and the focus ring. */
export const CONTROL = clsx("cursor-pointer", MOTION, FOCUS);
