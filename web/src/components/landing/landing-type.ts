import clsx from "clsx";

// Type roles of the landing (spec C85 §1.3): font size / line height per band,
// phone (under 744), tablet (744 to 1179) and desktop (1180 and up), where
// display, section and chapter scale with the viewport up to their 1440 size.
// The card roles (name to money) are the Figma card components' own type and
// never grow with the cards. A role carries no text colour: `ty` adds the
// role's own ink or the one the caller names, so an element never holds two
// text-colour utilities.
export const TYPE = {
  display:
    "font-ln-display font-bold tracking-[-0.02em] [width:min-content] text-[48px] leading-[46px] min-[744px]:text-[72px] min-[744px]:leading-[68px] min-[1180px]:text-[length:clamp(80px,6.667vw,96px)] min-[1180px]:leading-[0.9375]",
  section:
    "font-ln-display font-bold tracking-[-0.015em] text-balance text-[34px] leading-10 min-[744px]:text-[48px] min-[744px]:leading-[52px] min-[1180px]:text-[length:clamp(56px,4.444vw,64px)] min-[1180px]:leading-[1.0625]",
  chapter:
    "font-ln-display font-bold tracking-[-0.01em] text-balance text-[28px] leading-8 min-[744px]:text-[40px] min-[744px]:leading-[44px] min-[1180px]:text-[length:clamp(48px,3.889vw,56px)] min-[1180px]:leading-[1.0714]",
  event:
    "font-ln-display font-bold text-[28px] leading-8 min-[744px]:text-[36px] min-[744px]:leading-10 min-[1180px]:text-[48px] min-[1180px]:leading-[52px]",
  step: "font-ln-display font-bold text-balance text-[26px] leading-[30px] min-[744px]:text-[32px] min-[744px]:leading-9 min-[1180px]:text-[40px] min-[1180px]:leading-[44px]",
  item: "font-ln-display font-medium text-balance text-[18px] leading-6 min-[744px]:text-[20px] min-[744px]:leading-[26px] min-[1180px]:text-[22px] min-[1180px]:leading-7",
  lead: "font-ln-body font-normal text-pretty text-[18px] leading-[27px] min-[744px]:text-[21px] min-[744px]:leading-[31px] min-[1180px]:text-[24px] min-[1180px]:leading-[34px]",
  body: "font-ln-body font-normal text-pretty text-base leading-6 min-[744px]:text-[17px] min-[744px]:leading-[26px]",
  eyebrow:
    "font-ln-body font-semibold text-[13px] leading-[18px] min-[744px]:text-[14px] min-[744px]:leading-5",
  caption:
    "font-ln-body font-normal text-[13px] leading-[18px] min-[744px]:text-[14px] min-[744px]:leading-5",
  meta: "font-ln-body font-normal text-base leading-6 min-[744px]:text-[18px] min-[744px]:leading-[26px] min-[1180px]:text-[20px] min-[1180px]:leading-7",
  button:
    "font-ln-body font-bold text-base leading-5 min-[744px]:text-[17px] min-[744px]:leading-5",
  navButton: "font-ln-body font-bold text-[15px] leading-5",
  link: "font-ln-body font-semibold text-[14px] leading-5",
  footerLink: "font-ln-body font-normal text-[14px] leading-5",
  code: "font-ln-mono font-normal text-[13px] leading-5 min-[1180px]:text-[14px] min-[1180px]:leading-[22px]",
  // card roles: the Figma Feed Post, Look Card, Designer Card, Pill and Fits You
  label: "font-ln-body font-semibold text-[12px] leading-4",
  name: "font-ln-display font-bold text-[14px] leading-5",
  bodyPrimary: "font-ln-body font-normal text-[14px] leading-[21px]",
  bodyStrong: "font-ln-body font-semibold text-[14px] leading-5",
  cardCaption: "font-ln-body font-normal text-[12px] leading-4",
  captionPrimary: "font-ln-body font-normal text-[12px] leading-4",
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
  onMedia: "text-ln-on-media",
  onMedia88: "text-ln-on-media/88",
} as const;

export type TypeRole = keyof typeof TYPE;
export type Ink = (typeof INK)[keyof typeof INK];

// The ink each role is drawn in unless the caller names another; the button
// roles take their colour from the button's variant.
const ROLE_INK: Record<TypeRole, Ink | null> = {
  display: INK.text,
  section: INK.text,
  chapter: INK.text,
  event: INK.onMedia,
  step: INK.text,
  item: INK.text,
  lead: INK.text2,
  body: INK.text2,
  eyebrow: INK.accent,
  caption: INK.text2,
  meta: INK.onMedia88,
  button: null,
  navButton: null,
  link: INK.text,
  footerLink: INK.text2,
  code: INK.text,
  label: INK.text,
  name: INK.text,
  bodyPrimary: INK.text,
  bodyStrong: INK.text,
  cardCaption: INK.text2,
  captionPrimary: INK.text,
  price: INK.text,
  count: INK.text,
  money: INK.text,
};

/** A type role with exactly one text colour: the role's own ink, or `ink` when given. */
export function ty(role: TypeRole, ink?: Ink): string {
  return clsx(TYPE[role], ink ?? ROLE_INK[role]);
}

/** Reading widths (§1.3): leads 640 (centred headers 760, the hero 560, steps 520), body 62ch. */
export const MEASURE = {
  lead: "max-w-[640px]",
  centred: "max-w-[760px]",
  hero: "max-w-[560px]",
  step: "max-w-[520px]",
  body: "max-w-[62ch]",
} as const;

// Keyboard focus ring, in the landing's accent, drawn at once (§1.6).
export const FOCUS =
  "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ln-accent";

// The one transition of every hover and press (§1.5, §1.6): colours only, on
// the app's one easing, 150 ms to hover and 80 ms into a press; none under
// Reduce Motion. Hover and press never move, shadow or filter anything.
export const MOTION =
  "transition-[color,background-color,border-color] duration-150 ease-standard active:duration-[80ms] motion-reduce:transition-none";

// The interaction states of §1.6, one per kind of control. Each pairs with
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
 * Link text on its column edge (§1.6, P10, P11a): a negative start margin of
 * the control's own padding, so the text sits on the column line and the
 * hover fill reaches out past it. `button` for a ghost LandingButton (16
 * under 744, 20 from 744), `buttonStacked` for one that starts a line only
 * where its row stacks (under 1180), `link` for the footer's 8 px link rows.
 */
export const EDGE = {
  button: "-ms-4 min-[744px]:-ms-5",
  buttonStacked: "max-[744px]:-ms-4 min-[744px]:max-[1180px]:-ms-5",
  link: "-mx-2",
} as const;

/** Every control: the pointer, the colour transition and the focus ring. */
export const CONTROL = clsx("cursor-pointer", MOTION, FOCUS);
