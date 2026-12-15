// Landing pictures: slug -> intrinsic size of the 960 px variant
// (scripts/generate-landing-images.mjs writes public/landing/<slug>.w480.webp
// and .w960.webp). Generated photographs of fictional people and illustrations
// of the product; no real person or garment is shown as someone's work.
export const LANDING_PICTURES = {
  "couple-agbada": [960, 1200],
  "designer-atelier": [960, 1200],
  "designer-red-gele": [960, 683],
  "feed-ankara-dress": [960, 1445],
  "gele-portrait": [960, 1440],
  "look-ankara-suit": [960, 369],
  "look-kaftan": [960, 1440],
  "look-red-carpet": [960, 1200],
  "market-ankara-suit": [960, 1200],
  "market-iro-buba": [960, 1200],
  "market-kaftan": [960, 1200],
  "sponsored-agbada": [960, 1200],
  "sponsored-ankara": [960, 1200],
  "sponsored-iro-buba": [960, 1200],
} as const;

export type LandingPicture = keyof typeof LANDING_PICTURES;
export const LANDING_WIDTHS = [480, 960] as const;
/**
 * Pictures with a width between the two. The hero's feed picture is the first screen's largest contentful paint, laid out
 * about 360 px wide: on a 1.75x phone that is 630 device px, where the 960 file is 95 KB and this 640 one is 53 KB.
 */
export const LANDING_EXTRA_WIDTHS: Partial<
  Record<LandingPicture, readonly number[]>
> = { "feed-ankara-dress": [640] };

/** Pictures that also have AVIF files at every width of landingWidths (the hero's feed picture: 36 KB against 53 KB at 640 px). */
export const LANDING_AVIF: readonly LandingPicture[] = ["feed-ankara-dress"];

/** Every width a picture has a file for, narrowest first. */
export function landingWidths(picture: LandingPicture): number[] {
  return [...LANDING_WIDTHS, ...(LANDING_EXTRA_WIDTHS[picture] ?? [])].sort(
    (a, b) => a - b,
  );
}

// Phone screens, each in Light and Dark (the feed from Figma file A; the rest taken from the app itself on an
// iPhone 17 Pro over the sample world, 13 Dec 2026, mobile/flutter integration_test/landing_screens_test.dart), laid out in the
// Phone Mockup's frame box: `phone-<screen>-<theme>.w411.webp` and
// `.w822.webp`, 411 by 869 at 1x (scripts/generate-landing-images.mjs).
export const PHONE_SCREENS = [
  "feed",
  "capture",
  "measurements",
  "body",
  "try-on",
  "request",
  "designer-profile",
  "orders",
  "vault",
  "reels",
] as const;
export type PhoneScreen = (typeof PHONE_SCREENS)[number];
export const PHONE_THEMES = ["light", "dark"] as const;
export const PHONE_WIDTHS = [411, 822] as const;
export const PHONE_SIZE = [411, 869] as const;
