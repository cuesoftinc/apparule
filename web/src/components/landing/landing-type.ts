import clsx from "clsx";

// Type roles of the landing (Figma text styles), Phone, Tablet and Desktop.
// Phone sizes are the phone frame's own (Display 36 and 26 headings, Body 14
// lead); Desktop is the desktop frame's (Landing Hero 64, Landing Section 40,
// Landing Lead 18). Tablet sits between. A role carries no text colour: `ty`
// adds the role's own ink or the one the caller names, so an element never
// holds two text-colour utilities.
export const TYPE = {
  eyebrow: "font-ln-body text-[12px] leading-4 font-semibold",
  hero: "font-ln-display font-bold text-[36px] leading-[42px] min-[744px]:text-[52px] min-[744px]:leading-[58px] xl:text-[64px] xl:leading-[68px] text-pretty",
  section:
    "font-ln-display font-bold text-[26px] leading-8 min-[744px]:text-[34px] min-[744px]:leading-10 lg:text-[40px] lg:leading-[46px] text-balance",
  lead: "font-ln-body font-normal text-[14px] leading-[21px] min-[744px]:text-base min-[744px]:leading-6 lg:text-[18px] lg:leading-7 text-balance",
  heading:
    "font-ln-display font-medium text-[18px] leading-[22px] text-balance",
  body: "font-ln-body font-normal text-[14px] leading-[21px] text-pretty",
  bodyPrimary:
    "font-ln-body font-normal text-[14px] leading-[21px] text-pretty",
  bodyStrong: "font-ln-body font-semibold text-[14px] leading-5",
  caption: "font-ln-body font-normal text-[12px] leading-4",
  captionPrimary: "font-ln-body font-normal text-[12px] leading-4",
  label: "font-ln-body font-semibold text-[12px] leading-4",
  button: "font-ln-body font-bold text-[15px] leading-5",
  code: "font-ln-mono font-normal text-[13px] leading-5",
  name: "font-ln-display font-bold text-[14px] leading-5",
  price:
    "font-ln-display font-bold text-base leading-5 [font-variant-numeric:tabular-nums]",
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
} as const;

export type TypeRole = keyof typeof TYPE;
export type Ink = (typeof INK)[keyof typeof INK];

// The ink each role is drawn in unless the caller names another; the Button
// role takes its colour from its variant.
const ROLE_INK: Record<TypeRole, Ink | null> = {
  eyebrow: INK.accent,
  hero: INK.text,
  section: INK.text,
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

// The wordmark link: dims on hover and press, one easing, none for Reduce Motion.
export const LOGO_LINK =
  "cursor-pointer transition-opacity duration-200 ease-standard motion-reduce:transition-none hover:opacity-70 active:opacity-60";

// Shared transition on every hover, press and focus change (one easing);
// switched off for Reduce Motion.
export const MOTION =
  "transition-[background-color,color,transform,box-shadow] duration-200 ease-standard motion-reduce:transition-none";
