// The Runway Walk venue: a Blender render (web/scripts/runway-venue/build.py)
// drawn as the backdrop, and the numbers that put the walker into it. The
// camera constants are the ones the render was made with, so a point on the
// runway at distance d lands on the same pixel in the plate and in the scene.
import type { PerspectiveCamera } from "three";
import { clamp01, lerp } from "./scene-math";

export const VENUE = {
  plates: {
    light: "/landing/runway/venue-light.webp",
    dark: "/landing/runway/venue-dark.webp",
  },
  /** Vertical field of view of the render, in degrees. */
  fov: 30,
  /** Camera height above the runway, in metres. */
  eye: 1.15,
  /** Lens shift of the render, as a fraction of the frame height (the view looks down). */
  shiftY: -0.127,
  /** Width over height of the plate. */
  plateAspect: 2,
  /** Her clip is played up to this frame: the gown's hem frays in the matte after it. */
  clipFrames: 112,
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
  /** Key from the spots overhead: gain at her head, and how much darker her hem is. */
  keyTop: number;
  keyFall: number;
  /** How strongly the lacquer shows her upside down, and how soft it is. */
  reflection: number;
  /** Opacity of her contact shadow. */
  shadow: number;
}

export const GRADE: Record<"light" | "dark", Grade> = {
  light: {
    tint: [1.0, 0.97, 0.93],
    lift: [0.012, 0.011, 0.01],
    saturation: 0.97,
    rim: [1.0, 0.88, 0.74],
    rimStrength: 0.5,
    haze: [0.62, 0.55, 0.5],
    hazeStrength: 0.1,
    keyTop: 0.08,
    keyFall: 0.2,
    reflection: 0.26,
    shadow: 0.55,
  },
  dark: {
    tint: [0.9, 0.86, 0.84],
    lift: [0.006, 0.005, 0.005],
    saturation: 0.95,
    rim: [1.0, 0.82, 0.66],
    rimStrength: 0.7,
    haze: [0.2, 0.17, 0.16],
    hazeStrength: 0.12,
    keyTop: 0.12,
    keyFall: 0.34,
    reflection: 0.24,
    shadow: 0.7,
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
