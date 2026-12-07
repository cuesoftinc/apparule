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
import type { PhoneScreen } from "./landing-pictures";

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
    alt: "The Body Capture screen: a front photo with the outline guide and Ready to Capture",
    stage: "picture",
    picture: "capture-front",
    seconds: 8,
  },
  measurements: {
    id: "measurements",
    device: "iphone",
    alt: "The Your Measurements screen: a list of measurements and Save to Vault",
    stage: "picture",
    picture: "measurements",
    seconds: 8,
  },
  body: {
    id: "body",
    device: "iphone",
    alt: "Your Body: the 3D body turning from the front to the side and back",
    stage: "pending",
    picture: null,
    seconds: 6,
  },
  "try-on": {
    id: "try-on",
    device: "iphone",
    alt: "Try On: a look placed on the 3D body with the fit of each area",
    stage: "pending",
    picture: null,
    seconds: 8,
  },
  request: {
    id: "request",
    device: "iphone",
    alt: "The Request an Outfit screen: the request to review and a Submit Request button",
    stage: "picture",
    picture: "request-review",
    seconds: 6,
  },
  "designer-profile": {
    id: "designer-profile",
    device: "iphone",
    alt: "A designer profile: counts, Follow and Message buttons and a grid of looks",
    stage: "picture",
    picture: "designer-profile",
    seconds: 8,
  },
  orders: {
    id: "orders",
    device: "iphone",
    alt: "The Orders screen: a list of made-to-measure orders with their status",
    stage: "picture",
    picture: "orders",
    seconds: 8,
  },
  vault: {
    id: "vault",
    device: "iphone",
    alt: "The Account and Data screen: download my data, Measurement Vault and delete account",
    stage: "picture",
    picture: "account-and-data",
    seconds: 8,
  },
  "reels-ios": {
    id: "reels-ios",
    device: "iphone",
    alt: "A Reel of a man in an Ankara suit with the Follow button and look tag",
    stage: "picture",
    picture: "reels",
    seconds: 6,
  },
  "feed-android": {
    id: "feed-android",
    device: "android",
    alt: "The Apparule feed: stories and a designer's post",
    stage: "picture",
    picture: "feed",
    seconds: 8,
  },
};

// Screens on the page today that no clip records: each stays until its
// section's piece drops it (P4 the photo check, P8 the age screen, P9 the
// iPhone feed, which becomes the Android clip).
const CAPTURE_CHECKING: Clip = {
  id: null,
  device: "iphone",
  alt: "The quality check screen: front and side photos with a list of what was checked",
  stage: "picture",
  picture: "capture-checking",
  seconds: 0,
};
const AGE_AND_CONSENT: Clip = {
  id: null,
  device: "iphone",
  alt: "The age screen: choose 18 or older, or 13 to 17 with a parent or guardian email",
  stage: "picture",
  picture: "age-and-parent-consent",
  seconds: 0,
};
const FEED_IPHONE: Clip = {
  ...CLIPS["feed-android"],
  id: null,
  device: "iphone",
};

// The devices each section shows today, in order. A section's piece replaces
// its list with the clips of its spec rows.
export const HOW_PHONES: readonly Clip[] = [
  CLIPS.capture,
  CAPTURE_CHECKING,
  CLIPS.request,
];
export const DESIGNER_PHONES: readonly Clip[] = [
  CLIPS["designer-profile"],
  CLIPS.orders,
];
export const TRUST_PHONES: readonly Clip[] = [CLIPS.vault, AGE_AND_CONSENT];
export const GET_PHONES: readonly Clip[] = [
  FEED_IPHONE,
  CLIPS["reels-ios"],
  CLIPS.measurements,
];

/** A clip file: `<id>-<theme>-<width>.<ext>` or the poster `<id>-<theme>-<first|last>.avif`. */
export function clipFile(
  id: ClipId,
  theme: (typeof CLIP_THEMES)[number],
  part: (typeof CLIP_WIDTHS)[number] | "first" | "last",
  ext: "webm" | "mp4" | "avif" = "avif",
): string {
  return `${CLIP_DIR}/${id}-${theme}-${part}.${ext}`;
}
