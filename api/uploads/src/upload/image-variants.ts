import { createHash } from "node:crypto";
import sharp from "sharp";
import type { StorageService, StoredObject } from "../storage/storage.service";

/**
 * Derived display sizes of an uploaded picture (docs/flows/image-delivery.md).
 * The cleaned JPEG master (<= 2048 px, quality 90) is kept untouched; next to
 * it go WebP copies at these widths, so a grid tile or an avatar never fetches
 * the master. A width at or past the master's own is skipped: the master is
 * that size already.
 */
export const VARIANT_WIDTHS = [320, 640, 1080] as const;

/**
 * WebP quality of the variants: the lowest setting whose worst case over the
 * sample set (production and staging looks, an avatar, a Reel poster and a
 * try-on render) keeps SSIMULACRA2 >= 80 and butteraugli max <= 2 against the
 * master resized to the same width, i.e. no visible loss at normal viewing
 * (docs/flows/image-delivery.md). mozjpeg needs as many bytes for the same
 * SSIMULACRA2 and never gets butteraugli under 2.4.
 */
export const VARIANT_QUALITY = 90;

/** The objects never change once written; their keys are never reused. */
export const IMMUTABLE_PUBLIC = "public, max-age=31536000, immutable";
export const IMMUTABLE_PRIVATE = "private, max-age=31536000, immutable";

/**
 * Kinds whose pictures are shown in the app and get the ladder. A capture's
 * measurement photos never do: they are inputs to measurement, stored as
 * cleaned and nothing else (ruling C25, flows/vault.md §1).
 */
const LADDER_KINDS = new Set([
  "post_media",
  "story",
  "ad_creative",
  "event_cover",
  "live_cover",
  "avatar",
  "sketch",
  "attachment",
]);

/** Kinds seen by anyone who can open the post, story or profile. */
const PUBLIC_KINDS = new Set([
  "post_media",
  "story",
  "ad_creative",
  "event_cover",
  "live_cover",
  "avatar",
]);

export const hasLadder = (kind: string): boolean => LADDER_KINDS.has(kind);

/** Cache-Control for a stored picture of this kind; none for a capture. */
export const cacheControlFor = (kind: string): string | undefined =>
  !hasLadder(kind)
    ? undefined
    : PUBLIC_KINDS.has(kind)
      ? IMMUTABLE_PUBLIC
      : IMMUTABLE_PRIVATE;

/** `<stem>.jpg` -> `<stem>.w<width>.webp`, the sibling api/common copies and signs with it. */
/**
 * The custom metadata key on a master that lists its copies' widths
 * ("320,640,1080"). Written at upload and by the backfill once every listed
 * copy exists; api/common reads it (storage.Variants) and offers no other.
 */
export const VARIANTS_METADATA = "variants";

export const variantsMetadata = (
  widths: readonly number[],
): Record<string, string> => ({
  [VARIANTS_METADATA]: [...widths].sort((a, b) => a - b).join(","),
});

export const variantKey = (masterKey: string, width: number): string =>
  `${masterKey.replace(/\.jpg$/, "")}.w${width}.webp`;

export interface Variant {
  width: number;
  height: number;
  data: Buffer;
}

/**
 * Encode the WebP ladder from a cleaned master (already rotated, EXIF gone).
 * sharp writes no metadata unless asked to, so the copies carry none either.
 */
export const encodeVariants = async (
  master: Buffer,
  masterWidth: number,
): Promise<Variant[]> => {
  const out: Variant[] = [];
  for (const width of VARIANT_WIDTHS) {
    if (width >= masterWidth) break;
    const { data, info } = await sharp(master)
      .resize({ width, withoutEnlargement: true })
      .webp({ quality: VARIANT_QUALITY, effort: 5, smartSubsample: true })
      .toBuffer({ resolveWithObject: true });
    out.push({ width: info.width, height: info.height, data });
  }
  return out;
};

const sha256 = (data: Buffer): string =>
  createHash("sha256").update(data).digest("hex");

/**
 * Store a cleaned master and, for a kind shown in the app, its WebP ladder
 * beside it. The ladder is written first, so a stored master means its copies
 * exist; a capture stores the master alone, byte for byte as cleaned.
 */
export const storePicture = async (
  storage: Pick<StorageService, "store">,
  kind: string,
  key: string,
  image: { data: Buffer; width: number },
): Promise<StoredObject> => {
  const cacheControl = cacheControlFor(kind);
  const written: number[] = [];
  if (hasLadder(kind)) {
    for (const variant of await encodeVariants(image.data, image.width)) {
      await storage.store(
        variantKey(key, variant.width),
        variant.data,
        "image/webp",
        sha256(variant.data),
        cacheControl,
      );
      written.push(variant.width);
    }
  }
  // The master goes last and records the copies that now exist: api/common
  // offers exactly these, never a width guessed from the naming convention.
  return storage.store(
    key,
    image.data,
    "image/jpeg",
    sha256(image.data),
    cacheControl,
    written.length ? variantsMetadata(written) : undefined,
  );
};
