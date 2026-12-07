import { describe, expect, it } from "vitest";
import {
  BLOCK,
  FLOW,
  bezierPoint,
  boxExit,
  cardHeight,
  curveLength,
  flowPhase,
  layoutFor,
  layoutNodes,
  linkControls,
  orbit,
  placeLinks,
  sectionProgress,
  type Layout,
} from "./layout";
import { GROUPS, LINKS, NODES } from "./services";

const LAYOUTS = [
  ["wide", { kind: "wide" as const }],
  ["bands of 4", { kind: "bands" as const, columns: 4 }],
  ["bands of 2", { kind: "bands" as const, columns: 2 }],
] as const;

function overlap(a: { x: number; z: number }, b: { x: number; z: number }) {
  return (
    Math.abs(a.x - b.x) < BLOCK.w - 0.001 &&
    Math.abs(a.z - b.z) < BLOCK.d - 0.001
  );
}

describe.each(LAYOUTS)("layout: %s", (_name, options) => {
  const layout: Layout = layoutNodes(options);

  it("places every service once and no two blocks overlap", () => {
    expect(Object.keys(layout.nodes).sort()).toEqual(
      NODES.map((n) => n.id).sort(),
    );
    const placed = Object.values(layout.nodes);
    expect(placed.length).toBe(NODES.length);
    for (let i = 0; i < placed.length; i++)
      for (let j = i + 1; j < placed.length; j++)
        expect(overlap(placed[i], placed[j])).toBe(false);
  });

  it("keeps every block inside the plate of its group", () => {
    for (const node of NODES) {
      const plate = layout.plates.find((p) => p.id === node.group)!;
      const spot = layout.nodes[node.id];
      expect(spot.x - BLOCK.w / 2).toBeGreaterThanOrEqual(
        plate.x - plate.w / 2,
      );
      expect(spot.x + BLOCK.w / 2).toBeLessThanOrEqual(plate.x + plate.w / 2);
      expect(spot.z - BLOCK.d / 2).toBeGreaterThanOrEqual(
        plate.z - plate.d / 2,
      );
      expect(spot.z + BLOCK.d / 2).toBeLessThanOrEqual(plate.z + plate.d / 2);
    }
  });

  it("keeps the plates apart and the whole layout centred", () => {
    for (let i = 0; i < layout.plates.length; i++)
      for (let j = i + 1; j < layout.plates.length; j++) {
        const a = layout.plates[i];
        const b = layout.plates[j];
        const apartX = Math.abs(a.x - b.x) >= (a.w + b.w) / 2 - 0.001;
        const apartZ = Math.abs(a.z - b.z) >= (a.d + b.d) / 2 - 0.001;
        expect(apartX || apartZ).toBe(true);
      }
    expect(layout.bounds.minX + layout.bounds.maxX).toBeCloseTo(0, 6);
    expect(layout.bounds.minZ + layout.bounds.maxZ).toBeCloseTo(0, 6);
  });
});

describe("layout order", () => {
  it("runs the groups left to right in the wide layout", () => {
    const layout = layoutNodes({ kind: "wide" });
    const xs = GROUPS.map((g) => layout.plates.find((p) => p.id === g.id)!.x);
    expect([...xs].sort((a, b) => a - b)).toEqual(xs);
  });

  it("stacks the groups top to bottom in the bands layout", () => {
    const layout = layoutNodes({ kind: "bands", columns: 2 });
    const zs = GROUPS.map((g) => layout.plates.find((p) => p.id === g.id)!.z);
    expect([...zs].sort((a, b) => a - b)).toEqual(zs);
  });

  it("picks the layout by width: wide only on a wide screen and a wide card", () => {
    expect(layoutFor(1198, 1280).kind).toBe("wide");
    expect(layoutFor(680, 744)).toEqual({ kind: "bands", columns: 4 });
    expect(layoutFor(361, 393)).toEqual({ kind: "bands", columns: 2 });
    expect(layoutFor(1000, 1024).kind).toBe("wide");
    expect(layoutFor(800, 1024).kind).toBe("bands");
  });

  it("sizes the card from its width, taller when the layout is taller", () => {
    const wide = layoutNodes({ kind: "wide" });
    const bands = layoutNodes({ kind: "bands", columns: 2 });
    expect(cardHeight(1200, wide, "wide")).toBeGreaterThan(380);
    expect(cardHeight(1200, wide, "wide")).toBeGreaterThan(
      cardHeight(900, wide, "wide"),
    );
    expect(cardHeight(361, bands, "bands")).toBeGreaterThan(
      cardHeight(361, wide, "wide"),
    );
  });
});

describe("links", () => {
  const layout = layoutNodes({ kind: "wide" });

  it("leaves a block at its edge, not its middle", () => {
    const a = { x: 0, z: 0 };
    const b = { x: 10, z: 0 };
    expect(boxExit(a, b, BLOCK.w / 2, BLOCK.d / 2)).toBeCloseTo(
      BLOCK.w / 2 / 10,
      6,
    );
    const c = { x: 0, z: 10 };
    expect(boxExit(a, c, BLOCK.w / 2, BLOCK.d / 2)).toBeCloseTo(
      BLOCK.d / 2 / 10,
      6,
    );
    expect(boxExit(a, a, 1, 1)).toBe(0);
  });

  it("draws one curve per link, between the two blocks, arcing above them", () => {
    const placed = placeLinks(layout);
    expect(placed).toHaveLength(LINKS.length);
    for (const { link, controls, length } of placed) {
      const from = layout.nodes[link.from];
      const to = layout.nodes[link.to];
      const [p0, p1, p2, p3] = controls;
      expect(Math.abs(p0[0] - from.x)).toBeLessThanOrEqual(BLOCK.w / 2 + 0.1);
      expect(Math.abs(p3[0] - to.x)).toBeLessThanOrEqual(BLOCK.w / 2 + 0.1);
      expect(p1[1]).toBeGreaterThan(p0[1]);
      expect(p2[1]).toBeGreaterThan(p3[1]);
      expect(length).toBeGreaterThan(
        Math.hypot(p3[0] - p0[0], p3[2] - p0[2]) - 1e-6,
      );
    }
  });

  it("walks a curve from its first point to its last", () => {
    const [p0, p1, p2, p3] = linkControls({ x: 0, z: 0 }, { x: 8, z: 3 });
    expect(bezierPoint([p0, p1, p2, p3], 0)).toEqual([...p0]);
    const end = bezierPoint([p0, p1, p2, p3], 1);
    end.forEach((v, i) => expect(v).toBeCloseTo(p3[i], 9));
    expect(curveLength([p0, p1, p2, p3])).toBeGreaterThan(
      Math.hypot(p3[0] - p0[0], p3[2] - p0[2]),
    );
  });
});

describe("flow", () => {
  it("is 0 when the card meets the bottom of the screen and 1 as it leaves the top", () => {
    expect(sectionProgress(800, 500, 800)).toBe(0);
    expect(sectionProgress(-500, 500, 800)).toBe(1);
    expect(sectionProgress(400, 500, 800)).toBeGreaterThan(0);
    expect(sectionProgress(2000, 500, 800)).toBe(0);
    expect(sectionProgress(-2000, 500, 800)).toBe(1);
    expect(sectionProgress(0, 0, 0)).toBe(0);
  });

  it("advances the light with scroll, forward only", () => {
    let last = -1;
    for (let p = 0; p <= 1.0001; p += 0.1) {
      const phase = flowPhase(p, 0, true);
      expect(phase).toBeGreaterThan(last);
      last = phase;
    }
    expect(flowPhase(1, 0, true) - flowPhase(0, 0, true)).toBeCloseTo(
      FLOW.scrollPhase,
      9,
    );
  });

  it("idles only with motion on", () => {
    expect(flowPhase(0.5, 10, true)).toBeGreaterThan(flowPhase(0.5, 0, true));
    expect(flowPhase(0.5, 10, false)).toBe(flowPhase(0.5, 0, false));
  });

  it("tilts the camera with scroll, and holds the middle for Reduce Motion", () => {
    expect(orbit(0, true).azimuth).toBeLessThan(0);
    expect(orbit(1, true).azimuth).toBeGreaterThan(0);
    expect(orbit(0.5, true).azimuth).toBeCloseTo(0, 9);
    expect(orbit(0, false)).toEqual(orbit(1, false));
    expect(orbit(0, false).azimuth).toBeCloseTo(0, 9);
    expect(Math.abs(orbit(0, true, "bands").azimuth)).toBeLessThan(
      Math.abs(orbit(0, true, "wide").azimuth),
    );
  });
});
