// @vitest-environment node
// The shipped walker (pack_walker.py): candidate B, her closed walk loop and her baked skirt.
import { readFileSync } from "node:fs";
import { join } from "node:path";
import { describe, expect, it } from "vitest";
import { loopFrames, skirtFrame, type WalkerInfo } from "./runwayWalker";
import { VENUE } from "./venue";

interface Gltf {
  animations: { name: string; samplers: { input: number; output: number }[] }[];
  accessors: { count: number; max?: number[]; min?: number[] }[];
  bufferViews: { byteOffset?: number; byteLength: number }[];
  meshes: {
    name: string;
    weights?: number[];
    primitives: { attributes: Record<string, number> }[];
  }[];
  skins: { joints: number[] }[];
  materials: { name: string }[];
  extras: { apparule_walker: WalkerInfo };
}

function readGlb() {
  const file = readFileSync(join(process.cwd(), "public", VENUE.walker));
  expect(file.readUInt32LE(0)).toBe(0x46546c67);
  const jsonLength = file.readUInt32LE(12);
  const gltf = JSON.parse(
    file.subarray(20, 20 + jsonLength).toString("utf8"),
  ) as Gltf;
  const binStart = 20 + jsonLength + 8;
  const bin = file.subarray(
    binStart,
    binStart + file.readUInt32LE(20 + jsonLength),
  );
  const view = (index: number) => {
    const v = gltf.bufferViews[index];
    const start = v.byteOffset ?? 0;
    expect(start + v.byteLength).toBeLessThanOrEqual(bin.length);
    const bytes = bin.subarray(start, start + v.byteLength);
    return bytes.buffer.slice(
      bytes.byteOffset,
      bytes.byteOffset + bytes.byteLength,
    );
  };
  return { gltf, view, size: file.length };
}

describe("the runway walker", () => {
  const { gltf, view, size } = readGlb();
  const info = gltf.extras.apparule_walker;

  it("is candidate B on her own 80-bone rig, with her eyes open", () => {
    expect(gltf.skins[0].joints).toHaveLength(80);
    const names = gltf.meshes.map((m) => m.name);
    for (const part of ["head", "hands", "hair", "gown"])
      expect(names).toContain(part);
    for (const mesh of gltf.meshes)
      for (const w of mesh.weights ?? []) expect(w).toBe(0);
    expect(gltf.materials.map((m) => m.name)).toContain("gown");
    expect(info.height).toBeGreaterThan(1.65);
    expect(info.height).toBeLessThan(1.85);
  });

  it("holds one walk loop, closed one frame after its last key so it never holds or jumps", () => {
    expect(gltf.animations.map((a) => a.name)).toEqual(["WALK"]);
    const period = info.frames / info.fps;
    for (const s of gltf.animations[0].samplers) {
      expect(gltf.accessors[s.input].max?.[0]).toBeCloseTo(period, 6);
      expect(gltf.accessors[s.input].min?.[0]).toBe(0);
    }
    // a runway walk: about two steps a second, a long stride
    expect(info.stepPerFrame * info.fps).toBeGreaterThan(1.4);
    expect(info.stepPerFrame * info.fps).toBeLessThan(2.1);
  });

  it("carries the skirt's cloth frames, every one inside its box, the hem just off the floor", () => {
    const s = info.skirt;
    expect(s.frames).toBe(info.frames);
    const positions = new Int16Array(view(s.positions));
    expect(positions.length).toBe(s.frames * s.verts * 3);
    expect(new Uint16Array(view(s.index)).length).toBe(s.indexCount);
    expect(new Float32Array(view(s.uv)).length).toBe(s.verts * 2);
    const out = new Float32Array(s.verts * 3);
    let lowest = Infinity;
    for (let k = 0; k < s.frames; k++) {
      skirtFrame(positions, s, k, out);
      for (let i = 0; i < out.length; i += 3) {
        for (let c = 0; c < 3; c++) {
          expect(out[i + c]).toBeGreaterThanOrEqual(s.lo[c] - 1e-4);
          expect(out[i + c]).toBeLessThanOrEqual(s.hi[c] + 1e-4);
        }
        lowest = Math.min(lowest, out[i + 1]);
      }
    }
    expect(lowest).toBeGreaterThan(-0.005);
    expect(lowest).toBeLessThan(0.08);
  });

  it("stays a page-sized download", () => {
    expect(size).toBeLessThan(6 * 1024 * 1024);
  });
});

describe("loop frames", () => {
  it("wraps from the last baked frame to the first", () => {
    expect(loopFrames(0, 30, 30)).toEqual({ i: 0, j: 1, a: 0 });
    const last = loopFrames(29.5 / 30, 30, 30);
    expect(last.i).toBe(29);
    expect(last.j).toBe(0);
    expect(last.a).toBeCloseTo(0.5, 6);
    expect(loopFrames(1 + 3 / 30, 30, 30).i).toBe(3);
    expect(loopFrames(-1 / 30, 30, 30).i).toBe(29);
  });
});
