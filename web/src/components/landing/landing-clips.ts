// The app recordings of the landing (spec C85 §1.7, lane A1): one clip per
// device, each a real recording of one task in the app, in Light and Dark.
// A clip moves through three stages as its files land, and A1 edits `stage`
// in the same commit as the files:
//   "picture"   today's Figma Phone Mockup picture of the screen, cropped to
//               the screen (landing-pictures.ts, phone-<picture>-<theme>);
//   "still"     A1's capture of the clip's last frame, both themes
//               (clips/<id>-<theme>-last.avif);
//   "recording" the clip itself: <id>-<theme>-<704|512>.<webm|mp4> and its
//               first and last frames (<id>-<theme>-first.avif, -last.avif).
// "pending" is a clip with nothing to show yet; a device never renders one
// (the fallback guard fails on a screen with no picture).
import { N_ } from "@/i18n/marker";
import type { PhoneScreen } from "./landing-pictures";
import { landingAsset } from "@/lib/public-asset";

export type DeviceKind = "iphone" | "android";

export const CLIP_IDS = [
  "capture",
  "measurements",
  "body",
  "try-on",
  "request",
  "designer-profile",
  "orders",
  "vault",
  "reels-ios",
  "feed-android",
] as const;
export type ClipId = (typeof CLIP_IDS)[number];

export type ClipStage = "pending" | "picture" | "still" | "recording";

export interface Clip {
  /** A1's clip id (the file names under public/landing/clips); null for a screen A1 does not record. */
  id: ClipId | null;
  device: DeviceKind;
  /** What the screen shows, read out for people who cannot see it; the video's accessible name. */
  alt: string;
  stage: ClipStage;
  /** Today's Figma picture of the screen, shown while the stage is "picture". */
  picture: PhoneScreen | null;
  /** The clip's length in seconds (§1.7), the budget its files are encoded to. */
  seconds: number;
}

export const CLIP_DIR = "/landing/clips";
export const CLIP_THEMES = ["light", "dark"] as const;
export const CLIP_WIDTHS = [512, 704] as const;

export const CLIPS: Record<ClipId, Clip> = {
  capture: {
    id: "capture",
    device: "iphone",
    alt: N_(
      "The Body Capture screen: a front photo with the outline guide and Ready to Capture",
    ),
    stage: "recording",
    picture: null,
    seconds: 8,
  },
  measurements: {
    id: "measurements",
    device: "iphone",
    alt: N_(
      "The Your Measurements screen: a list of measurements and Save to Vault",
    ),
    stage: "recording",
    picture: null,
    seconds: 8,
  },
  body: {
    id: "body",
    device: "iphone",
    alt: N_(
      "Your Body: the 3D body from the front with the bust, waist and hip lines and their values",
    ),
    stage: "picture",
    picture: "body",
    seconds: 6,
  },
  "try-on": {
    id: "try-on",
    device: "iphone",
    alt: N_("Try On: a look placed on the 3D body with the fit of each area"),
    stage: "picture",
    picture: "try-on",
    seconds: 8,
  },
  request: {
    id: "request",
    device: "iphone",
    alt: N_(
      "The Request an Outfit screen: the request to review and a Submit Request button",
    ),
    stage: "recording",
    picture: "request",
    seconds: 6,
  },
  "designer-profile": {
    id: "designer-profile",
    device: "iphone",
    alt: N_(
      "A designer profile: counts, Follow and Message buttons and a grid of looks",
    ),
    stage: "recording",
    picture: "designer-profile",
    seconds: 8,
  },
  orders: {
    id: "orders",
    device: "iphone",
    alt: N_(
      "The Orders screen: a list of made-to-measure orders with their status",
    ),
    stage: "recording",
    picture: "orders",
    seconds: 8,
  },
  vault: {
    id: "vault",
    device: "iphone",
    alt: N_(
      "The Account and Data screen, then the private Measurement Vault with its values",
    ),
    stage: "recording",
    picture: "vault",
    seconds: 8,
  },
  "reels-ios": {
    id: "reels-ios",
    device: "iphone",
    alt: N_(
      "A Reel of a lace gown from Atelier Ifeoma with the Follow button and look tag, then a swipe to the next Reel",
    ),
    stage: "recording",
    picture: "reels",
    seconds: 6,
  },
  "feed-android": {
    id: "feed-android",
    device: "android",
    alt: N_("The Apparule feed: stories and a designer's post"),
    stage: "picture",
    picture: "feed",
    seconds: 8,
  },
};

// The devices each section shows, in the spec's order and clips (§1.7, §0.4):
// How It Works the clips of its five steps in step order, For Designers the
// profile then the orders, Trust the vault alone, Get the App the iPhone
// Reels then the Android feed.
export const HOW_PHONES: readonly Clip[] = [
  CLIPS.capture,
  CLIPS.measurements,
  CLIPS.body,
  CLIPS["try-on"],
  CLIPS.request,
];
export const DESIGNER_PHONES: readonly Clip[] = [
  CLIPS["designer-profile"],
  CLIPS.orders,
];
export const TRUST_PHONES: readonly Clip[] = [CLIPS.vault];
export const GET_PHONES: readonly Clip[] = [
  CLIPS["reels-ios"],
  CLIPS["feed-android"],
];

/** A clip file: `<id>-<theme>-<width>.<ext>` or the poster `<id>-<theme>-<first|last>.avif`. */
export function clipFile(
  id: ClipId,
  theme: (typeof CLIP_THEMES)[number],
  part: (typeof CLIP_WIDTHS)[number] | "first" | "last",
  ext: "webm" | "mp4" | "avif" = "avif",
): string {
  return landingAsset(`${CLIP_DIR}/${id}-${theme}-${part}.${ext}`);
}

/** The poster's narrow copy (see scripts/generate-landing-small-variants.mjs) and the poster itself, 704 wide. */
export const POSTER_WIDTHS = { small: 352, full: 704 } as const;

/** The srcset of a clip's first or last frame. */
export function posterSrcSet(
  id: ClipId,
  theme: (typeof CLIP_THEMES)[number],
  part: "first" | "last",
): string {
  // prettier-ignore
  const small = landingAsset(`${CLIP_DIR}/${id}-${theme}-${part}.w${POSTER_WIDTHS.small}.avif`);
  return `${small} ${POSTER_WIDTHS.small}w, ${clipFile(id, theme, part)} ${POSTER_WIDTHS.full}w`;
}
