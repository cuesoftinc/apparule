// The narrower copies of the landing's cut-outs and the Google Play badge, made by
// scripts/generate-landing-small-variants.mjs (keep the widths in sync). The picture's own file is the
// widest rung, labelled with its real width; every URL goes through landingAsset, so it carries its ?v=.
import { landingAsset } from "@/lib/public-asset";
import { OBJECT_FILES, type ObjectKind } from "./object-files";

export const OBJECT_WIDTHS = [256, 512] as const;
export const BADGE_WIDTH = 322;
export const BADGE_FULL_WIDTH = 564;

/** The srcset of a clay object: the copies narrower than the file, then the file. */
export function objectSrcSet(kind: ObjectKind): string {
  const own = OBJECT_FILES[kind][0];
  return [
    ...OBJECT_WIDTHS.filter((w) => w < own).map(
      (w) => `${landingAsset(`/landing/objects/${kind}.w${w}.webp`)} ${w}w`,
    ),
    `${landingAsset(`/landing/objects/${kind}.webp`)} ${own}w`,
  ].join(", ");
}
