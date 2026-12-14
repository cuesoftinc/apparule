// The ladder of an API picture (docs/flows/image-delivery.md): api/uploads
// keeps the JPEG master and writes WebP copies 320, 640 and 1080 px wide; the
// API signs each and sends them as `variants`, narrowest first. A signed URL
// cannot be rewritten into another size, so the global loader (demo-image-loader)
// cannot pick one, and next/image would label each copy with its own config
// widths (128w on the 320 file). Picture builds the srcset from the ladder.
import demoImageLoader, { isDemoPicture } from "./demo-image-loader";

export interface PictureRung {
  width: number;
  height: number;
  url: string;
}

/**
 * The URL next/image asks for at `width`: the narrowest rung that covers it,
 * else the master (`src`). A demo picture keeps its own pre-built variants.
 */
export function pictureUrl(
  src: string,
  width: number,
  rungs: readonly PictureRung[] | undefined,
): string {
  const rung = rungs?.find((r) => r.width >= width);
  if (rung) return rung.url;
  return demoImageLoader({ src, width });
}

/** The srcset of a ladder: each copy once, labelled with its real width. */
export function ladderSrcSet(rungs: readonly PictureRung[]): string {
  return [...rungs]
    .sort((a, b) => a.width - b.width)
    .map((r) => `${r.url} ${r.width}w`)
    .join(", ");
}

/** Whether next/image can build an honest srcset for `src`: only the demo pool has files at its config widths. */
export const hasSizedCopies = (src: string): boolean => isDemoPicture(src);
