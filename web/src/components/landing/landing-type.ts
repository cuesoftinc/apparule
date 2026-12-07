// Type roles of the landing (Figma text styles), Phone, Tablet and Desktop.
// Phone sizes are the phone frame's own (Display 36 and 26 headings, Body 14
// lead); Desktop is the desktop frame's (Landing Hero 64, Landing Section 40,
// Landing Lead 18). Tablet sits between.
export const TYPE = {
  eyebrow:
    "font-ln-body text-[12px] leading-4 font-semibold text-ln-accent-pressed",
  hero: "font-ln-display font-bold text-[36px] leading-[42px] min-[744px]:text-[52px] min-[744px]:leading-[58px] lg:text-[64px] lg:leading-[68px] text-ln-text",
  section:
    "font-ln-display font-bold text-[26px] leading-8 min-[744px]:text-[34px] min-[744px]:leading-10 lg:text-[40px] lg:leading-[46px] text-ln-text",
  lead: "font-ln-body font-normal text-[14px] leading-[21px] min-[744px]:text-base min-[744px]:leading-6 lg:text-[18px] lg:leading-7 text-ln-text-2",
  heading:
    "font-ln-display font-medium text-[18px] leading-[22px] text-ln-text",
  body: "font-ln-body font-normal text-[14px] leading-[21px] text-ln-text-2",
  bodyPrimary:
    "font-ln-body font-normal text-[14px] leading-[21px] text-ln-text",
  bodyStrong: "font-ln-body font-semibold text-[14px] leading-5 text-ln-text",
  caption: "font-ln-body font-normal text-[12px] leading-4 text-ln-text-2",
  captionPrimary: "font-ln-body font-normal text-[12px] leading-4 text-ln-text",
  label: "font-ln-body font-semibold text-[12px] leading-4 text-ln-text",
  labelFits: "font-ln-body font-semibold text-[12px] leading-4 text-ln-fits",
  button: "font-ln-body font-bold text-[15px] leading-5",
  code: "font-ln-mono font-normal text-[13px] leading-5 text-ln-text",
  name: "font-ln-display font-bold text-[14px] leading-5 text-ln-text",
  price:
    "font-ln-display font-bold text-base leading-5 text-ln-text [font-variant-numeric:tabular-nums]",
  count:
    "font-ln-display font-medium text-[14px] leading-5 text-center text-ln-text [font-variant-numeric:tabular-nums]",
  money: "font-ln-display font-medium text-[18px] leading-[22px] text-ln-text",
} as const;

// Keyboard focus ring, in the landing's accent.
export const FOCUS =
  "focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-ln-accent";

// Shared transition on every hover, press and focus change (one easing);
// switched off for Reduce Motion.
export const MOTION =
  "transition-[background-color,color,transform,box-shadow] duration-200 ease-standard motion-reduce:transition-none";
