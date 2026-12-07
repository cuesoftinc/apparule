import { describe, expect, it } from "vitest";
import { PerspectiveCamera, Vector3 } from "three";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import {
  figureDistance,
  GRADE,
  placeVenueCamera,
  plateCover,
  screenY,
  STILL_PROGRESS,
  VENUE,
  venueLight,
  walkerDistance,
  walkerFrame,
  walkerKey,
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
    expect(project(camera, 1.2, 0, -5).x).toBeCloseTo(0.7464, 3);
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
  it("plays frames the matte has, from her first step, and the still is one of them", () => {
    expect(VENUE.walkFrom).toBeGreaterThanOrEqual(0);
    expect(VENUE.walkTo).toBeLessThanOrEqual(WALKER.frames - 1);
    expect(VENUE.walkTo - VENUE.walkFrom).toBeGreaterThan(48);
    expect(walkerFrame(0)).toBe(VENUE.walkFrom);
    expect(walkerFrame(1)).toBe(VENUE.walkTo);
    expect(STILL_PROGRESS).toBeGreaterThan(0);
    expect(STILL_PROGRESS).toBeLessThan(1);
    expect(walkerFrame(STILL_PROGRESS)).toBeCloseTo(VENUE.stillFrame, 6);
  });

  it("starts where she steps: the clip before walkFrom has her standing", () => {
    // her hem moves down the frame only once she walks towards the camera
    const still = WALKER.hem.slice(0, VENUE.walkFrom - 6);
    expect(Math.max(...still) - Math.min(...still)).toBeLessThanOrEqual(2);
    const walking = WALKER.hem.slice(VENUE.walkFrom, VENUE.walkTo);
    expect(Math.max(...walking) - Math.min(...walking)).toBeGreaterThan(20);
  });
});

describe("rig", () => {
  it("is the one the render reads", () => {
    const build = readFileSync(
      join(process.cwd(), "scripts/runway-venue/build.py"),
      "utf8",
    );
    expect(build).toContain("venue-rig.json");
    expect(build).not.toMatch(/CAM_FOV\s*=\s*\d/);
  });
});

describe("walker key", () => {
  const span = (mode: "light" | "dark") =>
    Array.from({ length: 41 }, (_, i) =>
      walkerKey(walkerDistance(i / 40), mode),
    );

  it("rises in a spot's pool and falls between pools, within a graded clip's range", () => {
    for (const mode of ["light", "dark"] as const) {
      const keys = span(mode);
      const gains = keys.map((k) => k.gain);
      expect(Math.max(...gains) - Math.min(...gains)).toBeGreaterThan(0.08);
      for (const k of keys) {
        // a graded clip takes about a sixth of a stop either way before she looks pumped
        expect(Math.abs(k.gain - 1)).toBeLessThanOrEqual(0.15);
        expect(k.fall).toBeGreaterThanOrEqual(0);
        expect(k.fall).toBeLessThan(1);
      }
    }
  });

  it("never jumps between two neighbouring scroll steps", () => {
    for (const mode of ["light", "dark"] as const) {
      const keys = span(mode);
      for (let i = 1; i < keys.length; i++)
        expect(Math.abs(keys[i].gain - keys[i - 1].gain)).toBeLessThan(0.05);
    }
  });

  it("only spots nearer the camera than her light her front", () => {
    // straight under the last spot a camera-facing surface catches none of its beam
    expect(venueLight(3.4, 1.5, "dark")).toBeLessThan(
      venueLight(4.7, 1.5, "dark"),
    );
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
