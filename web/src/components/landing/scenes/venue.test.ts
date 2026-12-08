import { describe, expect, it } from "vitest";
import { PerspectiveCamera, Vector3 } from "three";
import { readFileSync } from "node:fs";
import { join } from "node:path";
import {
  frontLight,
  placeVenueCamera,
  plateCover,
  screenY,
  spotReach,
  VENUE,
  venueExposure,
  venueSpots,
  walkerDistance,
  walkTime,
} from "./venue";
import RIG from "./venue-rig.json";

const project = (camera: PerspectiveCamera, x: number, y: number, z: number) =>
  new Vector3(x, y, z).project(camera);
// Candidate B in her heels, read from walker.glb (runwayWalker.test.ts checks the file).
const HER_HEIGHT = 1.743;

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

  it("narrows to the band of the plate a wide canvas shows, so she still stands on its runway", () => {
    const wide = new PerspectiveCamera();
    const aspect = 2.1;
    placeVenueCamera(wide, aspect);
    wide.updateMatrixWorld(true);
    const band = plateCover(aspect).y;
    for (const [distance, height] of [
      [5, 0],
      [8, 1.78],
      [12, 0.3],
    ] as const) {
      expect(project(wide, 0, height, -distance).y * band).toBeCloseTo(
        screenY(height, distance),
        4,
      );
    }
  });

  it("is a horizon above the middle: the view looks down", () => {
    expect(project(camera, 0, VENUE.eye, -50).y).toBeGreaterThan(0.2);
  });
});

describe("her walk", () => {
  it("walks towards the camera at an even pace and holds at both ends", () => {
    expect(walkerDistance(0)).toBe(VENUE.walkFrom);
    expect(walkerDistance(1)).toBe(VENUE.walkTo);
    expect(walkerDistance(0.5)).toBeCloseTo(
      (VENUE.walkFrom + VENUE.walkTo) / 2,
      6,
    );
    expect(walkerDistance(-1)).toBe(walkerDistance(0));
    expect(walkerDistance(2)).toBe(walkerDistance(1));
  });

  it("stands in the venue at the end, her head well under the frame's top and her feet in it", () => {
    const d = walkerDistance(1);
    // the old walk ended with her head on the top edge and the doorway's lintel
    expect(screenY(HER_HEIGHT, d)).toBeLessThan(0.76);
    expect(screenY(0, d)).toBeGreaterThan(-0.9);
    // she still fills over half the frame's height, up close
    expect((screenY(HER_HEIGHT, d) - screenY(0, d)) / 2).toBeGreaterThan(0.6);
  });

  it("starts far enough down the runway to be seen walking, and big enough to read", () => {
    const d = walkerDistance(0);
    expect(VENUE.walkFrom - VENUE.walkTo).toBeGreaterThan(5);
    expect((screenY(HER_HEIGHT, d) - screenY(0, d)) / 2).toBeGreaterThan(0.25);
  });

  it("advances the walk clip exactly as far as she moves, so the planted foot never slides", () => {
    const stride = 1.745;
    for (const [a, b] of [
      [0, 0.25],
      [0.3, 0.9],
      [0.5, 0.51],
    ]) {
      const moved = walkerDistance(a) - walkerDistance(b);
      expect((walkTime(b, stride) - walkTime(a, stride)) * stride).toBeCloseTo(
        moved,
        9,
      );
    }
    expect(walkTime(0, stride)).toBe(0);
  });

  it("shows Reduce Motion one moment of the walk", () => {
    expect(VENUE.stillProgress).toBeGreaterThan(0);
    expect(VENUE.stillProgress).toBeLessThan(1);
  });
});

describe("rig", () => {
  it("is the one the render reads, camera, exposure and lights", () => {
    const build = readFileSync(
      join(process.cwd(), "scripts/runway-venue/build.py"),
      "utf8",
    );
    expect(build).toContain("venue-rig.json");
    expect(build).not.toMatch(/CAM_FOV\s*=\s*\d/);
    expect(build).toContain('RIG["exposure"][MODE]');
    expect(build).toContain('SPOTS["watts"][MODE]');
    expect(build).toContain('SPOTS["color"]');
    expect(venueExposure("light")).toBe(RIG.exposure.light);
    expect(venueExposure("dark")).toBe(RIG.exposure.dark);
  });

  it("gives her the plate's twelve spots at the render's power", () => {
    for (const mode of ["light", "dark"] as const) {
      const spots = venueSpots(mode);
      expect(spots).toHaveLength(2 * RIG.spots.ys.length);
      for (const spot of spots) {
        expect(spot.intensity).toBeCloseTo(
          RIG.spots.watts[mode] / (4 * Math.PI),
          6,
        );
        expect(spot.position[1]).toBeCloseTo(RIG.spots.z, 6);
        // every spot aims down at the lacquer, away from the camera
        expect(spot.target[1]).toBe(0);
        expect(spot.target[2]).toBeLessThan(spot.position[2]);
      }
      expect(frontLight(mode).intensity).toBeCloseTo(
        RIG.front.watts[mode] / Math.PI,
        6,
      );
    }
  });

  it("keys her front from the pools she walks into: the brightest spot is nearer the camera than her", () => {
    let lit = 0;
    const steps = 40;
    for (let i = 0; i <= steps; i++) {
      const d = walkerDistance(i / steps);
      const chest: [number, number, number] = [0, 1.3, -d];
      const ranked = venueSpots("dark")
        .map((spot) => ({ spot, reach: spotReach(spot, chest, [0, 0, 1]) }))
        .sort((a, b) => b.reach - a.reach);
      if (ranked[0].reach <= 0) continue;
      lit += 1;
      expect(ranked[0].spot.position[2]).toBeGreaterThan(-d);
    }
    // she walks through pools and the dark between them, never all lit nor all dark
    expect(lit).toBeGreaterThan(steps * 0.3);
    expect(lit).toBeLessThan(steps);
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
