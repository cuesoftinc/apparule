// Client-side shrink of a picked photo before upload (flows/vault.md §1,
// docs/flows/image-delivery.md): the gateway re-encodes every picture to a
// JPEG of at most 2048 px at quality 90, so a 12 MP phone photo sent whole
// costs 3-5 MB of upload for pixels that are thrown away. A photo already
// within the bound is sent as it is (no second encode); the measurement
// photos are never touched (MEASUREMENT_FIELDS).

/** The gateway's own bound (api/uploads MAX_IMAGE_EDGE). */
export const MAX_EDGE = 2048;
/**
 * Above the gateway's 90, so the gateway's second encode loses little: a
 * client encode at 90 cost its master about 2 SSIMULACRA2 points, at 95 about 1.
 */
export const QUALITY = 0.95;
/** A capture's photos are measurement inputs: they go up exactly as taken. */
export const MEASUREMENT_FIELDS: ReadonlySet<string> = new Set([
  "image_front",
  "image_side",
]);

const RASTER = /^image\/(jpeg|png|webp)$/;

/**
 * The photo scaled to MAX_EDGE on its long edge as a JPEG, with its EXIF
 * orientation applied and its metadata (GPS included) gone; the file itself
 * when it is within the bound, not a raster this browser decodes (HEIC, a
 * clip), or anything fails along the way.
 */
export async function shrinkPhoto(file: File): Promise<File> {
  if (!RASTER.test(file.type) || typeof createImageBitmap !== "function")
    return file;
  let bitmap: ImageBitmap;
  try {
    bitmap = await createImageBitmap(file, { imageOrientation: "from-image" });
  } catch {
    return file;
  }
  try {
    const long = Math.max(bitmap.width, bitmap.height);
    if (long <= MAX_EDGE) return file;
    const scale = MAX_EDGE / long;
    const canvas = document.createElement("canvas");
    canvas.width = Math.round(bitmap.width * scale);
    canvas.height = Math.round(bitmap.height * scale);
    const ctx = canvas.getContext("2d");
    if (!ctx) return file;
    ctx.fillStyle = "#ffffff";
    ctx.fillRect(0, 0, canvas.width, canvas.height);
    ctx.imageSmoothingQuality = "high";
    ctx.drawImage(bitmap, 0, 0, canvas.width, canvas.height);
    const blob = await new Promise<Blob | null>((resolve) =>
      canvas.toBlob(resolve, "image/jpeg", QUALITY),
    );
    if (!blob) return file;
    return new File([blob], `${file.name.replace(/\.[^.]+$/, "")}.jpg`, {
      type: "image/jpeg",
      lastModified: file.lastModified,
    });
  } finally {
    bitmap.close();
  }
}

const shrunk = new WeakMap<File, Promise<File>>();

/** shrinkPhoto once per file, so a retried upload sends the same bytes. */
export function shrinkOnce(file: File): Promise<File> {
  let done = shrunk.get(file);
  if (!done) {
    done = shrinkPhoto(file);
    shrunk.set(file, done);
  }
  return done;
}
