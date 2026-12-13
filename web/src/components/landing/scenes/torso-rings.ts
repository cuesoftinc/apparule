import type { Band } from "./body";

/** Girth of an elliptical section a torso band spans (Ramanujan). */
function girth(band: Band): number {
  const a = band.xmax;
  const b = (band.zmax - band.zmin) / 2;
  return Math.PI * (3 * (a + b) - Math.sqrt((3 * a + b) * (a + 3 * b)));
}

export interface TorsoLevels {
  chest: number;
  waist: number;
  hip: number;
}

/** Heights of the bust, waist and seat rings read off the mesh: the fullest girth round the bust, the narrowest between seat and bust, the fullest above the crotch. */
export function torsoLevels(
  band: (y: number) => Band,
  height: number,
): TorsoLevels {
  const scan = (from: number, to: number) => {
    const levels: number[] = [];
    for (let y = from * height; y <= to * height; y += 0.01) levels.push(y);
    return levels;
  };
  const best = (levels: number[], score: (y: number) => number) =>
    levels.reduce((a, b) => (score(b) > score(a) ? b : a));
  const apex = best(scan(0.7, 0.755), (y) => band(y).zmax);
  const chest = best(
    scan(0.7, 0.755).filter((y) => Math.abs(y - apex) <= 0.03),
    (y) => girth(band(y)),
  );
  const waist = best(scan(0.56, 0.7), (y) => -girth(band(y)));
  const hip = best(
    scan(0.475, 0.56).filter((y) => y < waist),
    (y) => girth(band(y)),
  );
  return { chest, waist, hip };
}
