// The ladder of an API picture (docs/flows/image-delivery.md): api/uploads
// keeps the JPEG master and writes WebP copies 320, 640 and 1080 px wide; the
// API signs each and sends them as `variants`, narrowest first. A signed URL
// cannot be rewritten into another size, so the global loader (demo-image-loader)
// cannot pick one; Picture builds a loader per picture from its own ladder.
import demoImageLoader from "./demo-image-loader";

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
