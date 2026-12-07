// The Runway Walk venue: a Blender render (web/scripts/runway-venue/build.py)
// drawn as the backdrop, and the numbers that put the walker into it. The
// camera, the plate size and the lights come from venue-rig.json, which the
// render reads too, so a point on the runway at distance d lands on the same
// pixel in the plate and in the scene, and her key follows the plate's spots.
import type { PerspectiveCamera } from "three";
import { clamp01, lerp } from "./scene-math";
import RIG from "./venue-rig.json";

export type VenueMode = "light" | "dark";

export const VENUE = {
  plates: {
    light: "/landing/runway/venue-light.webp",
    dark: "/landing/runway/venue-dark.webp",
  },
  /** Vertical field of view of the render, in degrees. */
  fov: RIG.camera.fov,
  /** Camera height above the runway, in metres. */
  eye: RIG.camera.eye,
  /** Lens shift of the render, as a fraction of the frame height (the view looks down). */
  shiftY: RIG.camera.shiftY,
  /** Width over height of the plate. */
  plateAspect: RIG.plate.width / RIG.plate.height,
  /** The clip frames the scroll plays: her first step, and her last frame. */
  walkFrom: 54,
  walkTo: 137,
  /** The frame the matted still stands for. */
  stillFrame: 110,
  /** The model's height in metres. */
  humanHeight: 1.78,
  /** Share of the frame height she fills at the start and at the end of the scroll. */
  fillStart: 0.42,
  fillEnd: 0.9,
} as const;

const TAN = Math.tan((VENUE.fov * Math.PI) / 360);

/** Distance from the camera at which the model fills `fill` of the frame height. */
export function figureDistance(fill: number): number {
  return VENUE.humanHeight / (2 * TAN * fill);
}

/** Her distance from the camera at scroll progress p: she walks at an even pace. */
export function walkerDistance(p: number): number {
  return lerp(
    figureDistance(VENUE.fillStart),
    figureDistance(VENUE.fillEnd),
    clamp01(p),
  );
}

/** The clip frame shown at scroll progress p: she steps as she comes closer, never glides. */
export function walkerFrame(p: number): number {
  return lerp(VENUE.walkFrom, VENUE.walkTo, clamp01(p));
}

/** The scroll progress the matted still stands for. */
export const STILL_PROGRESS =
  (VENUE.stillFrame - VENUE.walkFrom) / (VENUE.walkTo - VENUE.walkFrom);

/** Vertical position, in normalised device coordinates, of a point `height` m above the runway at distance d. */
export function screenY(height: number, distance: number): number {
  return (height - VENUE.eye) / (distance * TAN) - 2 * VENUE.shiftY;
}

/**
 * How much of the plate the canvas shows: the plate is cropped at the sides for a canvas
 * narrower than it, and at the top and bottom for a wider one.
 */
export function plateCover(aspect: number): { x: number; y: number } {
  const plate = VENUE.plateAspect;
  return aspect <= plate
    ? { x: aspect / plate, y: 1 }
    : { x: 1, y: plate / aspect };
}

type Vec = [number, number, number];
const sub = (a: Vec, b: Vec): Vec => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const len = (a: Vec) => Math.hypot(a[0], a[1], a[2]);
const dot = (a: Vec, b: Vec) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];
const smoothstep01 = (t: number) => {
  const x = clamp01(t);
  return x * x * (3 - 2 * x);
};

/**
 * Light reaching a camera-facing surface (her front) on the runway's centre line, `height` m up
 * and `distance` m from the camera, from the plate's spots and front light, in the render's own
 * units and coordinates (Blender's: x across, y down the runway, z up). The spots all aim away
 * from the camera, so only those nearer the camera than her reach her front.
 */
export function venueLight(
  distance: number,
  height: number,
  mode: VenueMode,
): number {
  const s = RIG.spots;
  const p: Vec = [0, distance, height];
  const cosHalf = Math.cos((s.angle * Math.PI) / 360);
  let light = 0;
  for (const side of [-1, 1]) {
    s.ys.forEach((y, i) => {
      const lamp: Vec = [side * s.x, y, s.z];
      const target: Vec = [
        -side * s.inset + (i % 2 ? s.spread : -s.spread),
        y + s.reach,
        0,
      ];
      const ray = sub(p, lamp);
      const r = len(ray);
      const aim = sub(target, lamp);
      // Cycles' spot mask: a smoothstep over the blend share of the cone's edge.
      const along = dot(ray, aim) / (r * len(aim));
      const mask = smoothstep01((along - cosHalf) / ((1 - cosHalf) * s.blend));
      const facing = Math.max(0, (distance - y) / r);
      light += (s.watts[mode] * mask * facing) / (4 * Math.PI * r * r);
    });
  }
  const f = RIG.front;
  const lamp: Vec = [0, f.y, f.z];
  const ray = sub(p, lamp);
  const r = len(ray);
  const aim = sub(f.aim as Vec, lamp);
  const out = Math.max(0, dot(ray, aim) / (r * len(aim)));
  light += ((f.watts[mode] / Math.PI) * out * ((distance - f.y) / r)) / (r * r);
  return light;
}

// Her shoulders and her hem, sampled over her body and her stride so a pool's edge rolls over
// her instead of switching on.
const UPPER = [1.25, 1.45, 1.65];
const LOWER = [0.12, 0.32, 0.52];
const DEPTH = Array.from({ length: 19 }, (_, i) => (i - 9) * 0.1);
const DEPTH_WEIGHT = DEPTH.map((dz) => Math.exp(-0.5 * (dz / 0.45) ** 2));
const DEPTH_TOTAL = DEPTH_WEIGHT.reduce((a, b) => a + b, 0);

function bodyLight(distance: number, heights: number[], mode: VenueMode) {
  let sum = 0;
  DEPTH.forEach((dz, i) => {
    for (const h of heights)
      sum += DEPTH_WEIGHT[i] * venueLight(distance + dz, h, mode);
  });
  return sum / (DEPTH_TOTAL * heights.length);
}

const WALK_SAMPLES = 32;
const WALK_AVERAGE = Object.fromEntries(
  (["light", "dark"] as const).map((mode) => {
    let sum = 0;
    for (let i = 0; i < WALK_SAMPLES; i++)
      sum += bodyLight(walkerDistance(i / (WALK_SAMPLES - 1)), UPPER, mode);
    return [mode, sum / WALK_SAMPLES];
  }),
) as Record<VenueMode, number>;

export interface Key {
  /** Exposure of her front against her average over the walk. */
  gain: number;
  /** How much darker her hem is than her shoulders, 0 to 1. */
  fall: number;
}

/**
 * The key the venue gives her at distance d: brighter in a spot's pool, dimmer between them,
 * her hem darker than her shoulders where the light comes steeply from above. The bounce and
 * haze of the room (`ambient`, a share of her average) soften it, and it is held within a graded
 * video's range, so she walks through the light and never pumps or burns.
 */
export function walkerKey(distance: number, mode: VenueMode): Key {
  const ambient = GRADE[mode].ambient * WALK_AVERAGE[mode];
  const upper = bodyLight(distance, UPPER, mode) + ambient;
  const lower = bodyLight(distance, LOWER, mode) + ambient;
  const ratio = Math.sqrt(upper / (WALK_AVERAGE[mode] + ambient));
  return {
    gain: 1 + KEY_SWING * Math.tanh((ratio - 1) / KEY_SWING),
    fall: clamp01(1 - lower / upper),
  };
}

/** The most her exposure may move either way over the walk. */
export const KEY_SWING = 0.14;

export interface Grade {
  /** Multiplies her colour: exposure and white balance. */
  tint: [number, number, number];
  /** Pulls her darks towards the venue's black. */
  lift: [number, number, number];
  saturation: number;
  /** Colour and strength of the edge light the lamps behind her give. */
  rim: [number, number, number];
  rimStrength: number;
  /** Colour her far distance fades into. */
  haze: [number, number, number];
  hazeStrength: number;
  /** Extra gain at her shoulders from the spots overhead, and the most her hem may fall off. */
  keyTop: number;
  keyFall: number;
  /** The room's bounce and haze, as a share of her average key, that softens the pools. */
  ambient: number;
  /** How strongly the lacquer shows her upside down, and how soft it is. */
  reflection: number;
  /** Opacity of her contact shadow. */
  shadow: number;
}

export const GRADE: Record<VenueMode, Grade> = {
  light: {
    tint: [1.0, 0.97, 0.93],
    lift: [0.012, 0.011, 0.01],
    saturation: 0.97,
    rim: [1.0, 0.88, 0.74],
    rimStrength: 0.5,
    haze: [0.62, 0.55, 0.5],
    hazeStrength: 0.1,
    keyTop: 0.08,
    keyFall: 0.22,
    ambient: 0.9,
    reflection: 0.26,
    shadow: 0.55,
  },
  dark: {
    tint: [0.88, 0.84, 0.82],
    lift: [0.006, 0.005, 0.005],
    saturation: 0.95,
    rim: [1.0, 0.82, 0.66],
    rimStrength: 0.7,
    haze: [0.06, 0.05, 0.05],
    hazeStrength: 0.14,
    keyTop: 0.12,
    keyFall: 0.38,
    ambient: 0.8,
    reflection: 0.22,
    shadow: 0.72,
  },
};

/**
 * Puts the camera where the render's was: on the runway's centre line at eye height, looking
 * straight down it, with the render's lens shift (the view looks down so the near runway fits).
 */
export function placeVenueCamera(camera: PerspectiveCamera, aspect: number) {
  camera.fov = VENUE.fov;
  camera.aspect = aspect;
  camera.position.set(0, VENUE.eye, 0);
  camera.lookAt(0, VENUE.eye, -10);
  camera.updateProjectionMatrix();
  camera.projectionMatrix.elements[9] = 2 * VENUE.shiftY;
  camera.projectionMatrixInverse.copy(camera.projectionMatrix).invert();
}
