// Where a 16:9 picture lands on the slideshow stage: object-cover crops it about its centre, and the stage scales it a little while its slide is up.
/** Pictures are 16:9; the walker's x and feet are percents of the picture. */
export const PICTURE_RATIO = 16 / 9;
/** The picture drifts from 4% to 9% larger while it is on stage. */
export const DRIFT_MIN = 1.04;
export const DRIFT_SPAN = 0.05;
export const DRIFT_HALF = 0.6;

export function clamp(value: number, min: number, max: number): number {
  return Math.min(max, Math.max(min, value));
}

/** How much larger than the stage a picture is along each axis (at least 1): the picture is as wide as the stage is tall times 16/9 when the stage is narrower than 16:9, and as tall as the stage is wide over 16/9 when it is wider. */
export function pictureCover(
  stageWidth: number,
  stageHeight: number,
): { x: number; y: number } {
  const sized = stageWidth > 0 && stageHeight > 0;
  return {
    x: sized ? Math.max(1, (stageHeight * PICTURE_RATIO) / stageWidth) : 1,
    y: sized ? Math.max(1, stageWidth / PICTURE_RATIO / stageHeight) : 1,
  };
}

/** Screen position, in percent of the stage, of a point at `pictureValue` percent of a picture that is `cover` times larger than the stage along that axis. */
export function screenPoint(
  pictureValue: number,
  cover: number,
  min: number,
  max: number,
): number {
  return clamp(50 + (pictureValue - 50) * cover, min, max);
}

/** Scale of the picture `d` slides from the one on stage (negative before it, positive after). */
export function driftAt(d: number): number {
  return (
    DRIFT_MIN + DRIFT_SPAN * clamp((d + DRIFT_HALF) / (2 * DRIFT_HALF), 0, 1)
  );
}
