// The segmentation service refuses a person whose mean luma is under 40
// (`min_luma`, api/segmentation/app/config.py); an uploaded photo is judged by
// the same number before it is sent.
export const MIN_PHOTO_LUMA = 40;

const SIDE = 64;

/** Mean luma (0 to 255) of the middle 60 percent of RGBA pixels, weighted as OpenCV's grayscale. */
export function lumaOfPixels(
  data: Uint8ClampedArray,
  width: number,
  height: number,
): number {
  const x0 = Math.floor(width * 0.2);
  const x1 = Math.ceil(width * 0.8);
  const y0 = Math.floor(height * 0.2);
  const y1 = Math.ceil(height * 0.8);
  let sum = 0;
  let count = 0;
  for (let y = y0; y < y1; y++) {
    for (let x = x0; x < x1; x++) {
      const i = (y * width + x) * 4;
      sum += 0.299 * data[i] + 0.587 * data[i + 1] + 0.114 * data[i + 2];
      count++;
    }
  }
  return count === 0 ? 255 : sum / count;
}

export function tooDark(luma: number): boolean {
  return luma < MIN_PHOTO_LUMA;
}

/** The photo's brightness read from the decoded image, or null when the browser cannot decode it here. */
export async function photoLuma(file: File): Promise<number | null> {
  try {
    const bitmap = await createImageBitmap(file);
    const canvas = document.createElement("canvas");
    canvas.width = SIDE;
    canvas.height = SIDE;
    const context = canvas.getContext("2d", { willReadFrequently: true });
    if (!context) return null;
    context.drawImage(bitmap, 0, 0, SIDE, SIDE);
    bitmap.close();
    return lumaOfPixels(
      context.getImageData(0, 0, SIDE, SIDE).data,
      SIDE,
      SIDE,
    );
  } catch {
    return null;
  }
}
