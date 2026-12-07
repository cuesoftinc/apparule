// Reads of a drawn video frame shared by the walkers (the home calendar's and
// the landing's runway scene): whether the frame carries its alpha, and whether
// a draw took. Both read a 2D canvas the frame was just drawn on.
type Ctx = CanvasRenderingContext2D;

/** The figure sits in the first frame's centre column: a draw that leaves it empty did not take. */
export function clipHasFigure(
  ctx: Ctx,
  width: number,
  height: number,
): boolean {
  try {
    const sample = ctx.getImageData(
      Math.round(width / 2) - 8,
      Math.round(height * 0.45),
      16,
      16,
    ).data;
    for (let i = 3; i < sample.length; i += 4) if (sample[i] > 0) return true;
    return false;
  } catch {
    return false;
  }
}

/** The clip's backdrop is transparent: all four corners of the drawn frame have no alpha. A frame decoded without its alpha plane (an engine that plays the HEVC clip but drops its alpha) is opaque there and would lay a solid slab over the runway. */
export function clipHasAlpha(ctx: Ctx, width: number, height: number): boolean {
  const patch = 8;
  try {
    for (const [x, y] of [
      [0, 0],
      [width - patch, 0],
      [0, height - patch],
      [width - patch, height - patch],
    ]) {
      const sample = ctx.getImageData(
        Math.max(0, x),
        Math.max(0, y),
        patch,
        patch,
      ).data;
      for (let i = 3; i < sample.length; i += 4)
        if (sample[i] > 8) return false;
    }
    return true;
  } catch {
    return false;
  }
}
