import { describe, expect, it } from "vitest";
import { PerspectiveCamera, Vector3 } from "three";
import {
  figureDistance,
  GRADE,
  placeVenueCamera,
  plateCover,
  screenY,
  VENUE,
  walkerDistance,
} from "./venue";
import { WALKER } from "./walkerTrack";

const project = (camera: PerspectiveCamera, x: number, y: number, z: number) =>
  new Vector3(x, y, z).project(camera);

describe("venue camera", () => {
  const camera = new PerspectiveCamera();
  placeVenueCamera(camera, VENUE.plateAspect);
  camera.updateMatrixWorld(true);

  it("puts a point on the runway where the render's camera does", () => {
    // Values read from Blender's world_to_camera_view with the render's camera.
    for (const [distance, height, ndc] of [
      [3.7, 0, -0.906],
      [3.7, 1.78, 0.8895],
      [5, 0, -0.6044],
      [8, 1.78, 0.5479],
    ] as const) {
      expect(project(camera, 0, height, -distance).y).toBeCloseTo(ndc, 3);
      expect(screenY(height, distance)).toBeCloseTo(ndc, 3);
    }
  });

  it("keeps the runway's edge on the same column as the render", () => {
    expect(project(camera, 1.2, 0, -5).x).toBeCloseTo(0.4478, 3);
  });

  it("is a horizon above the middle: the view looks down", () => {
    expect(project(camera, 0, VENUE.eye, -50).y).toBeGreaterThan(0.2);
  });
});

describe("walker distance", () => {
  it("fills the frame height she is asked to", () => {
    for (const fill of [VENUE.fillStart, VENUE.fillEnd]) {
      const d = figureDistance(fill);
      const span = (screenY(VENUE.humanHeight, d) - screenY(0, d)) / 2;
      expect(span).toBeCloseTo(fill, 5);
    }
  });

  it("walks towards the camera and ends big, with her feet inside the frame", () => {
    expect(walkerDistance(0)).toBeGreaterThan(walkerDistance(0.5));
    expect(walkerDistance(0.5)).toBeGreaterThan(walkerDistance(1));
    expect(walkerDistance(-1)).toBe(walkerDistance(0));
    expect(walkerDistance(2)).toBe(walkerDistance(1));
    const d = walkerDistance(1);
    expect(screenY(0, d)).toBeGreaterThan(-1);
    expect(screenY(VENUE.humanHeight, d)).toBeLessThan(1);
    expect(VENUE.fillEnd).toBeGreaterThanOrEqual(0.85);
  });
});

describe("clip", () => {
  it("stops before the frames where the matte frays", () => {
    expect(VENUE.clipFrames).toBeLessThanOrEqual(WALKER.frames - 1);
    expect(VENUE.stillFrame).toBeLessThanOrEqual(VENUE.clipFrames);
  });
});

describe("plate cover", () => {
  it("crops the sides for a narrow canvas and the top for a wide one", () => {
    expect(plateCover(VENUE.plateAspect)).toEqual({ x: 1, y: 1 });
    expect(plateCover(0.9).x).toBeCloseTo(0.9 / VENUE.plateAspect, 5);
    expect(plateCover(16 / 9).x).toBeGreaterThan(0.85);
    expect(plateCover(0.9).y).toBe(1);
    expect(plateCover(2.4)).toEqual({ x: 1, y: VENUE.plateAspect / 2.4 });
  });
});

describe("grade", () => {
  it("has a look for both themes with no channel past its range", () => {
    for (const look of Object.values(GRADE)) {
      for (const v of [...look.tint, ...look.lift, ...look.rim, ...look.haze]) {
        expect(v).toBeGreaterThanOrEqual(0);
        expect(v).toBeLessThanOrEqual(1.2);
      }
      expect(look.reflection).toBeLessThan(0.6);
    }
  });
});
