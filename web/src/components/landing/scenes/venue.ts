// The Runway Walk venue: a Blender render (web/scripts/runway-venue/build.py)
// drawn as the backdrop, and the numbers that put the walker into it. The
// camera, the plate size, the exposure and the lights come from venue-rig.json,
// which the render reads too, so a point on the runway at distance d lands on
// the same pixel in the plate and in the scene, and the spots that pool on the
// plate's lacquer are the lights that key her.
import type { PerspectiveCamera } from "three";
import { clamp01, lerp } from "./scene-math";
import RIG from "./venue-rig.json";

export type VenueMode = "light" | "dark";

export const VENUE = {
  plates: {
    light: "/landing/runway/venue-light.webp",
    dark: "/landing/runway/venue-dark.webp",
  },
  /** The venue round her walk, as she sees it: her ambient light and reflections. */
  env: {
    light: "/landing/runway/venue-light-env.hdr",
    dark: "/landing/runway/venue-dark-env.hdr",
  },
  /** Candidate B with her catwalk and her simulated skirt (pack_walker.py). */
  walker: "/landing/runway/walker.glb",
  /** Vertical field of view of the render, in degrees. */
  fov: RIG.camera.fov,
  /** Camera height above the runway, in metres. */
  eye: RIG.camera.eye,
  /** Lens shift of the render, as a fraction of the frame height (the view looks down). */
  shiftY: RIG.camera.shiftY,
  /** Width over height of the plate. */
  plateAspect: RIG.plate.width / RIG.plate.height,
  /** Her distance from the camera at the start and at the end of the scroll, in metres. */
  walkFrom: 12,
  walkTo: 5.2,
  /** The scroll progress Reduce Motion shows her at, mid-stride. */
  stillProgress: 0.62,
} as const;

const TAN = Math.tan((VENUE.fov * Math.PI) / 360);

/** Her distance from the camera at scroll progress p: she walks at an even pace. */
export function walkerDistance(p: number): number {
  return lerp(VENUE.walkFrom, VENUE.walkTo, clamp01(p));
}

/**
 * The walk clip's time at scroll progress p: the clip's root moves `stride` metres a second,
 * so her planted foot stays where it is on the lacquer while the scroll moves her.
 */
export function walkTime(p: number, stride: number): number {
  return (VENUE.walkFrom - walkerDistance(p)) / stride;
}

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

/** The render's exposure, in stops: the scene's tone mapping takes the same. */
export function venueExposure(mode: VenueMode): number {
  return RIG.exposure[mode];
}

type Vec = [number, number, number];

export interface Spot {
  /** Lamp and aim point, in three.js's axes (x across, y up, z towards the camera). */
  position: Vec;
  target: Vec;
  /** Radiant intensity in the render's units (its watts over 4 pi), so she takes its light. */
  intensity: number;
  /** Half the cone, in radians, and the share of it that fades. */
  angle: number;
  penumbra: number;
  color: Vec;
}

// Blender's axes (x across, y down the runway, z up) to three.js's.
const toThree = (x: number, y: number, z: number): Vec => [x, z, -y];

/** The plate's twelve spots, as the render places and aims them. */
export function venueSpots(mode: VenueMode): Spot[] {
  const s = RIG.spots;
  const out: Spot[] = [];
  for (const side of [-1, 1]) {
    s.ys.forEach((y, i) => {
      const spread = i % 2 ? s.spread : -s.spread;
      out.push({
        position: toThree(side * s.x, y, s.z),
        target: toThree(-side * s.inset + spread, y + s.reach, 0),
        intensity: s.watts[mode] / (4 * Math.PI),
        angle: (s.angle * Math.PI) / 360,
        penumbra: s.blend,
        color: s.color as Vec,
      });
    });
  }
  return out;
}

/**
 * The front light behind the camera, as a spot: an area light of power P throws P / pi
 * along its axis and falls off with the cosine, which a wide, fully soft cone follows.
 */
export function frontLight(mode: VenueMode): Spot {
  const f = RIG.front;
  return {
    position: toThree(0, f.y, f.z),
    target: toThree(f.aim[0], f.aim[1], f.aim[2]),
    intensity: f.watts[mode] / Math.PI,
    angle: (75 * Math.PI) / 180,
    penumbra: 1,
    color: f.color as Vec,
  };
}

const sub = (a: Vec, b: Vec): Vec => [a[0] - b[0], a[1] - b[1], a[2] - b[2]];
const len = (a: Vec) => Math.hypot(a[0], a[1], a[2]);
const dot = (a: Vec, b: Vec) => a[0] * b[0] + a[1] * b[1] + a[2] * b[2];

/**
 * How much of a spot reaches a point (three.js axes) facing `normal`: its cone, with three.js's
 * penumbra, its inverse square and the cosine. Used to pick the spots that light her now.
 */
export function spotReach(spot: Spot, point: Vec, normal: Vec): number {
  const ray = sub(point, spot.position);
  const r = len(ray);
  const aim = sub(spot.target, spot.position);
  const cos = dot(ray, aim) / (r * len(aim));
  const outer = Math.cos(spot.angle);
  const inner = Math.cos(spot.angle * (1 - spot.penumbra));
  const t = clamp01((cos - outer) / Math.max(1e-6, inner - outer));
  const cone = t * t * (3 - 2 * t);
  const facing = Math.max(0, -dot(ray, normal) / r);
  return (spot.intensity * cone * facing) / (r * r);
}

/**
 * Puts the camera where the render's was: on the runway's centre line at eye height, looking
 * straight down it, with the render's lens shift (the view looks down so the near runway fits).
 * A canvas wider than the plate shows a band of it (`plateCover`), so the lens narrows to that band.
 */
export function placeVenueCamera(camera: PerspectiveCamera, aspect: number) {
  const band = plateCover(aspect).y;
  camera.fov = (2 * Math.atan(TAN * band) * 180) / Math.PI;
  camera.aspect = aspect;
  camera.position.set(0, VENUE.eye, 0);
  camera.lookAt(0, VENUE.eye, -10);
  camera.updateProjectionMatrix();
  camera.projectionMatrix.elements[9] = (2 * VENUE.shiftY) / band;
  camera.projectionMatrixInverse.copy(camera.projectionMatrix).invert();
}
