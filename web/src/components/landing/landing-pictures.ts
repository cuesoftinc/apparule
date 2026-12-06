// Landing pictures: slug -> intrinsic size of the 960 px variant
// (scripts/generate-landing-images.mjs writes public/landing/<slug>.w480.webp
// and .w960.webp). Generated photographs of fictional people and illustrations
// of the product; no real person or garment is shown as someone's work.
export const LANDING_PICTURES = {
  "ankara-cloths": [960, 1060],
  "body-mesh": [960, 1000],
  "body-outline": [960, 1000],
  "body-still": [960, 738],
  "body-two-photos": [960, 1000],
  "body-your-body": [960, 1000],
  "couple-agbada": [960, 1200],
  "designer-atelier": [960, 1200],
  "designer-red-gele": [960, 683],
  "feed-ankara-dress": [960, 1445],
  "garment-3d": [960, 1000],
  "gele-portrait": [960, 1440],
  "look-ankara-suit": [960, 369],
  "look-kaftan": [960, 1440],
  "look-red-carpet": [960, 1200],
  "market-ankara-suit": [960, 1200],
  "market-iro-buba": [960, 1200],
  "market-kaftan": [960, 1200],
  "runway-entrance": [960, 960],
  "runway-pose": [960, 960],
  "runway-turn": [960, 958],
  "runway-walk": [960, 962],
  "sponsored-agbada": [960, 1200],
  "sponsored-ankara": [960, 1200],
  "sponsored-iro-buba": [960, 1200],
  sketch: [960, 1280],
  "tailor-seams": [960, 1280],
} as const;

export type LandingPicture = keyof typeof LANDING_PICTURES;
export const LANDING_WIDTHS = [480, 960] as const;

// Phone Mockup screens of Figma file A (Components page), each in Light and
// Dark: `phone-<screen>-<theme>.w411.webp` and `.w822.webp`, 411 by 869 at 1x.
export const PHONE_SCREENS = [
  "capture-front",
  "capture-checking",
  "measurements",
  "request-review",
  "account-and-data",
  "age-and-parent-consent",
  "feed",
  "reels",
  "designer-profile",
  "orders",
] as const;
export type PhoneScreen = (typeof PHONE_SCREENS)[number];
export const PHONE_THEMES = ["light", "dark"] as const;
export const PHONE_WIDTHS = [411, 822] as const;
export const PHONE_SIZE = [411, 869] as const;
