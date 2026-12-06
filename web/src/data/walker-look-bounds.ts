// The tolerances the walker's look is held to on the render (e2e/walker-look.spec.ts) and fitted to.

/** Her film grain over the picture's, both measured as the noise of their quietest windows. */
export const GRAIN_RATIO = [0.8, 1.25] as const;
/** A picture cleaner than this (levels) is read by the absolute gap alone: both noises are under one level of an 8-bit render, where Chromium and WebKit round a grain of a few thousandths of an alpha differently. */
export const GRAIN_CLEAN_BELOW = 1;
/** The widest gap in levels, between her noise and a clean picture's, that still matches. */
export const GRAIN_CLEAN_GAP = 0.25;
/** The luminance of her lit cloth over that of the lit surfaces round her: her cream cloth reflects more than the floor and walls it is read against, so the band sits above 1, and it is wide enough for London, whose ground reads 1.55 times brighter at desktop than at phone (a window in the crop). */
export const LIGHT_RATIO = [0.9, 1.5] as const;
/** The most her lit cloth's colour cast (log of red over blue, read off the plainer half of each) may differ from the lit surfaces' round her: a quarter. */
export const CAST_GAP = 0.25;

/** Whether her noise matches the picture's: inside GRAIN_RATIO, or, for a picture under GRAIN_CLEAN_BELOW levels, within GRAIN_CLEAN_GAP of it. */
export function grainMatches(her: number, picture: number): boolean {
  if (!(picture > 0) || !(her >= 0)) return false;
  const ratio = her / picture;
  if (ratio >= GRAIN_RATIO[0] && ratio <= GRAIN_RATIO[1]) return true;
  return (
    picture < GRAIN_CLEAN_BELOW && Math.abs(her - picture) <= GRAIN_CLEAN_GAP
  );
}

/** Whether her lit cloth's luminance matches the venue's lit surfaces. */
export function lightMatches(ratio: number): boolean {
  return ratio >= LIGHT_RATIO[0] && ratio <= LIGHT_RATIO[1];
}

/** Whether her colour cast matches the venue's. */
export function castMatches(gap: number): boolean {
  return gap <= CAST_GAP;
}

/** The most of her partly clear edge pixels that may sit darker than both the solid pixel beside them and the picture behind: a halo. */
export const DARK_RING_MAX = 0.02;

/** Whether her edge is free of a dark halo. */
export function ringMatches(share: number): boolean {
  return share >= 0 && share <= DARK_RING_MAX;
}
