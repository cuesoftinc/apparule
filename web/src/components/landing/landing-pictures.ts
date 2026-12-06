// Landing pictures: slug -> intrinsic size of the 960 px variant
// (scripts/generate-landing-images.mjs writes public/landing/<slug>.w480.webp
// and .w960.webp). Illustrations of the product; no real person or garment is
// shown as someone's work.
export const LANDING_PICTURES = {
  "ankara-cloths": [960, 1060],
  "body-mesh": [960, 1000],
  "body-outline": [960, 1000],
  "body-still": [960, 738],
  "body-two-photos": [960, 1000],
  "body-your-body": [960, 1000],
  "couple-agbada": [960, 1200],
  "designer-red-gele": [960, 683],
  "feed-ankara-dress": [960, 1445],
  "garment-3d": [960, 1000],
  "gele-portrait": [960, 1440],
  "look-ankara-suit": [960, 369],
  "look-iro-buba": [960, 383],
  "look-kaftan": [960, 1440],
  "runway-entrance": [960, 960],
  "runway-pose": [960, 960],
  "runway-turn": [960, 958],
  "runway-walk": [960, 962],
  sketch: [960, 1280],
  "tailor-seams": [960, 1280],
} as const;

export type LandingPicture = keyof typeof LANDING_PICTURES;
export const LANDING_WIDTHS = [480, 960] as const;
