import { describe, expect, it } from "vitest";
import {
  CARD_INSET,
  FLOW,
  ICON,
  PLATE_CLEAR,
  TILE,
  ZONE_CLEAR,
  cardHeight,
  captionRect,
  elevation,
  flowPhase,
  iconTextureSize,
  layoutFor,
  layoutNodes,
  nameBox,
  nodeBox,
  openDepth,
  orbit,
  routeLinks,
  screenLength,
  sectionProgress,
  tileDepth,
  zoneLabelRect,
  type Layout,
  type Point,
  type Rect,
} from "./layout";
import { GROUPS, LINKS, NODES, ZONES } from "./services";

const LAYOUTS = [
  ["wide", { kind: "wide" as const }],
  ["bands of 4 (iPad)", { kind: "bands" as const, columns: 4 }],
  ["bands of 2 (phone)", { kind: "bands" as const, columns: 2 }],
] as const;

const overlaps = (a: Rect, b: Rect) =>
  a.minX < b.maxX - 1e-6 &&
  b.minX < a.maxX - 1e-6 &&
  a.minZ < b.maxZ - 1e-6 &&
  b.minZ < a.maxZ - 1e-6;

const within = (inner: Rect, outer: Rect) =>
  inner.minX >= outer.minX - 1e-6 &&
  inner.maxX <= outer.maxX + 1e-6 &&
  inner.minZ >= outer.minZ - 1e-6 &&
  inner.maxZ <= outer.maxZ + 1e-6;

/** Does the segment a-b pass through the inside of a rect (not just touch it)? */
function crosses(a: Point, b: Point, r: Rect): boolean {
  const steps = Math.ceil(Math.hypot(b[0] - a[0], b[1] - a[1]) / 0.05);
  for (let i = 0; i <= steps; i++) {
    const t = i / Math.max(1, steps);
    const x = a[0] + (b[0] - a[0]) * t;
    const z = a[1] + (b[1] - a[1]) * t;
    if (
      x > r.minX + 1e-6 &&
      x < r.maxX - 1e-6 &&
      z > r.minZ + 1e-6 &&
      z < r.maxZ - 1e-6
    )
      return true;
  }
  return false;
}

describe.each(LAYOUTS)("layout: %s", (_name, options) => {
  const layout: Layout = layoutNodes(options);
  const boxes = NODES.map((n) => ({
    id: n.id,
    box: nodeBox(layout, layout.nodes[n.id]),
  }));

  it("places every component once and no two tiles or names overlap", () => {
    expect(Object.keys(layout.nodes).sort()).toEqual(
      NODES.map((n) => n.id).sort(),
    );
    for (let i = 0; i < boxes.length; i++)
      for (let j = i + 1; j < boxes.length; j++)
        expect(
          overlaps(boxes[i].box, boxes[j].box),
          `${boxes[i].id} ${boxes[j].id}`,
        ).toBe(false);
  });

  it("gives the illustration its own proportions on screen: the tile is deep enough for it", () => {
    const k = Math.sin(elevation(layout.kind));
    expect(layout.tileD).toBeCloseTo(tileDepth(layout.kind), 9);
    expect((layout.tileD - TILE.pad * 2) * k).toBeCloseTo(ICON, 9);
  });

  it("keeps every tile inside its group's plate and every plate inside its zone", () => {
    for (const node of NODES) {
      const plate = layout.plates.find((p) => p.id === node.group)!;
      expect(
        within(nodeBox(layout, layout.nodes[node.id]), plate),
        node.id,
      ).toBe(true);
    }
    for (const zone of ZONES)
      for (const group of zone.groups) {
        const plate = layout.plates.find((p) => p.id === group)!;
        const box = layout.zones.find((z) => z.id === zone.id)!;
        expect(within(plate, box), `${group} in ${zone.id}`).toBe(true);
      }
  });

  it("draws three zones apart from each other, only the Cloud dashed, and centres the whole map", () => {
    expect(layout.zones.map((z) => z.id)).toEqual([
      "clients",
      "cloud",
      "providers",
    ]);
    expect(layout.zones.filter((z) => z.dashed).map((z) => z.id)).toEqual([
      "cloud",
    ]);
    for (let i = 0; i < layout.zones.length; i++)
      for (let j = i + 1; j < layout.zones.length; j++)
        expect(overlaps(layout.zones[i], layout.zones[j])).toBe(false);
    for (let i = 0; i < layout.plates.length; i++)
      for (let j = i + 1; j < layout.plates.length; j++)
        expect(overlaps(layout.plates[i], layout.plates[j])).toBe(false);
    expect(layout.bounds.minX + layout.bounds.maxX).toBeCloseTo(0, 6);
    expect(layout.bounds.minZ + layout.bounds.maxZ).toBeCloseTo(0, 6);
    expect(layout.plates.filter((p) => p.drawn).map((p) => p.id)).toEqual([
      "gateway",
      "data",
      "workers",
    ]);
  });

  describe("arrows", () => {
    const routes = routeLinks(layout);

    it("routes every link, once", () => {
      expect(routes.map((r) => r.link.id)).toEqual(LINKS.map((l) => l.id));
    });

    it("runs only across and along, never on a slant", () => {
      for (const { link, points } of routes) {
        expect(points.length, link.id).toBeGreaterThanOrEqual(2);
        for (let i = 1; i < points.length; i++) {
          const dx = Math.abs(points[i][0] - points[i - 1][0]);
          const dz = Math.abs(points[i][1] - points[i - 1][1]);
          expect(Math.min(dx, dz), `${link.id} segment ${i}`).toBeLessThan(
            1e-9,
          );
        }
      }
    });

    it("starts at the edge of the source tile and ends at the edge of the target, pointing into it", () => {
      for (const { link, points, toSide } of routes) {
        const from = nodeBox(layout, layout.nodes[link.from]);
        const to = nodeBox(layout, layout.nodes[link.to]);
        const near = (p: Point, r: Rect) =>
          p[0] >= r.minX - 0.1 &&
          p[0] <= r.maxX + 0.1 &&
          p[1] >= r.minZ - 0.1 &&
          p[1] <= r.maxZ + 0.1;
        expect(near(points[0], from), `${link.id} start`).toBe(true);
        const end = points[points.length - 1];
        const before = points[points.length - 2];
        expect(near(end, to), `${link.id} end`).toBe(true);
        const into = {
          left: [1, 0],
          right: [-1, 0],
          back: [0, 1],
          front: [0, -1],
        }[toSide];
        const dx = Math.sign(end[0] - before[0]);
        const dz = Math.sign(end[1] - before[1]);
        expect([dx, dz], `${link.id} points into ${link.to}`).toEqual(into);
        // Long enough for its arrowhead.
        expect(
          Math.hypot(end[0] - before[0], end[1] - before[1]),
        ).toBeGreaterThanOrEqual(0.4);
      }
    });

    it("never runs under a tile or a name it does not connect", () => {
      for (const { link, points } of routes)
        for (const { id, box } of boxes) {
          if (id === link.from || id === link.to) continue;
          for (let i = 1; i < points.length; i++)
            expect(
              crosses(points[i - 1], points[i], box),
              `${link.id} under ${id}`,
            ).toBe(false);
        }
    });

    it("never runs across a group it does not connect (no arrow crosses a band it has nothing to do with)", () => {
      for (const { link, points } of routes) {
        const groups = new Set([
          NODES.find((n) => n.id === link.from)!.group,
          NODES.find((n) => n.id === link.to)!.group,
        ]);
        for (const plate of layout.plates) {
          if (groups.has(plate.id)) continue;
          for (let i = 1; i < points.length; i++)
            expect(
              crosses(points[i - 1], points[i], plate),
              `${link.id} across ${plate.id}`,
            ).toBe(false);
        }
      }
    });

    it("keeps clear of every zone name and group caption", () => {
      const labels = [
        ...layout.zones.map((z) => ({ id: z.id, box: zoneLabelRect(z) })),
        ...layout.plates
          .filter((p) => p.drawn)
          .map((p) => ({ id: p.id, box: captionRect(p) })),
      ];
      for (const { link, points } of routes)
        for (const { id, box } of labels)
          for (let i = 1; i < points.length; i++)
            expect(
              crosses(points[i - 1], points[i], box),
              `${link.id} over the ${id} name`,
            ).toBe(false);
    });

    it("never runs beside a zone's outline or a plate's edge, where the two would read as one line", () => {
      const k = Math.sin(elevation(layout.kind));
      const edges = [
        ...layout.zones.map((r) => ({ id: r.id, r, clear: ZONE_CLEAR })),
        ...layout.plates
          .filter((p) => p.drawn)
          .map((r) => ({ id: r.id, r, clear: PLATE_CLEAR })),
      ];
      let checked = 0;
      for (const { link, points } of routes)
        for (let i = 1; i < points.length; i++) {
          const [a, b] = [points[i - 1], points[i]];
          checked++;
          for (const { id, r, clear } of edges) {
            if (Math.abs(a[0] - b[0]) < 1e-9) {
              if (Math.abs(a[1] - b[1]) <= 0.3) continue;
              for (const x of [r.minX, r.maxX])
                expect(
                  Math.abs(a[0] - x) < clear - 1e-6 &&
                    Math.max(a[1], b[1]) > r.minZ &&
                    Math.min(a[1], b[1]) < r.maxZ,
                  `${link.id} runs beside the ${id} edge`,
                ).toBe(false);
            } else {
              if (Math.abs(a[0] - b[0]) <= 0.3) continue;
              for (const z of [r.minZ, r.maxZ])
                expect(
                  Math.abs(a[1] - z) < clear / k - 1e-6 &&
                    Math.max(a[0], b[0]) > r.minX &&
                    Math.min(a[0], b[0]) < r.maxX,
                  `${link.id} runs beside the ${id} edge`,
                ).toBe(false);
            }
          }
        }
      expect(checked).toBeGreaterThan(LINKS.length);
    });

    it("points every arrowhead at a tile's side or top, never up into its name from below", () => {
      for (const { link, fromSide, toSide } of routes) {
        expect(toSide, `${link.id} into ${link.to}`).not.toBe("front");
        if (link.both)
          expect(fromSide, `${link.id} back into ${link.from}`).not.toBe(
            "front",
          );
      }
    });

    it("runs a bundle (one kind, one shared end) out of one port, as one trunk", () => {
      const bundles = new Map<string, typeof routes>();
      for (const r of routes)
        if (r.bundle)
          bundles.set(r.bundle, [...(bundles.get(r.bundle) ?? []), r]);
      expect(bundles.size).toBeGreaterThan(0);
      for (const [key, members] of bundles) {
        expect(members.length, key).toBeGreaterThan(1);
        const end = key.endsWith(":from") ? 0 : -1;
        const ports = new Set(
          members.map((m) =>
            (end === 0 ? m.points[0] : m.points.at(-1)!).join(),
          ),
        );
        expect(ports.size, key).toBe(1);
      }
    });

    it("leaves a tile's own path and never doubles back over itself", () => {
      for (const { link, points } of routes)
        expect(screenLength(points, layout.kind), link.id).toBeGreaterThan(0.4);
    });
  });
});

describe("names side by side", () => {
  const WIDTHS = [
    288, 320, 361, 390, 430, 520, 600, 680, 744, 834, 1024, 1198, 1440,
  ];
  it.each(WIDTHS)("never run into each other in a row, at %i px", (widthPx) => {
    const layout = layoutNodes({ ...layoutFor(widthPx, 390), widthPx });
    const rect = (id: string, label: string) => {
      const p = layout.nodes[id];
      return (
        nameBox(layout, p, label) ?? {
          minX: p.x - TILE.w / 2,
          maxX: p.x + TILE.w / 2,
          minZ: p.z + layout.tileD / 2,
          maxZ: p.z + layout.tileD / 2 + 1,
        }
      );
    };
    let compared = 0;
    for (let i = 0; i < NODES.length; i++)
      for (let j = i + 1; j < NODES.length; j++) {
        const a = rect(NODES[i].id, NODES[i].label);
        const b = rect(NODES[j].id, NODES[j].label);
        compared++;
        expect(overlaps(a, b), `${NODES[i].label} and ${NODES[j].label}`).toBe(
          false,
        );
      }
    expect(compared).toBeGreaterThan(100);
  });
});

describe("layout order", () => {
  it("runs the groups left to right in the wide layout", () => {
    const layout = layoutNodes({ kind: "wide" });
    const xs = GROUPS.map((g) => {
      const p = layout.plates.find((q) => q.id === g.id)!;
      return (p.minX + p.maxX) / 2;
    });
    expect([...xs].sort((a, b) => a - b)).toEqual(xs);
  });

  it("stacks the groups top to bottom in the bands, one group per band", () => {
    const layout = layoutNodes({ kind: "bands", columns: 2 });
    const plates = GROUPS.map((g) => layout.plates.find((p) => p.id === g.id)!);
    for (let i = 1; i < plates.length; i++)
      expect(plates[i].minZ).toBeGreaterThan(plates[i - 1].maxZ);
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
    expect(cardHeight(1200, wide)).toBeGreaterThan(380);
    expect(cardHeight(1200, wide)).toBeGreaterThan(cardHeight(900, wide));
    expect(cardHeight(361, bands)).toBeGreaterThan(cardHeight(361, wide));
  });
});

/** Lane length two segments share (both along x or both along z on one line), and whether they run opposite ways. */
function sharedLane(a: [Point, Point], b: [Point, Point]) {
  const along = (s: [Point, Point]) =>
    Math.abs(s[0][1] - s[1][1]) < 1e-9 ? 0 : 1;
  const axis = along(a);
  if (axis !== along(b)) return { length: 0, opposite: false };
  const line = 1 - axis;
  if (Math.abs(a[0][line] - b[0][line]) > 1e-6)
    return { length: 0, opposite: false };
  const lo = Math.max(
    Math.min(a[0][axis], a[1][axis]),
    Math.min(b[0][axis], b[1][axis]),
  );
  const hi = Math.min(
    Math.max(a[0][axis], a[1][axis]),
    Math.max(b[0][axis], b[1][axis]),
  );
  return {
    length: Math.max(0, hi - lo),
    opposite:
      Math.sign(a[1][axis] - a[0][axis]) !== Math.sign(b[1][axis] - b[0][axis]),
  };
}
/** Length two parallel segments run one grid lane apart (a quarter unit), where they read as one double stroke. */
function besideLane(a: [Point, Point], b: [Point, Point]) {
  const along = (s: [Point, Point]) =>
    Math.abs(s[0][1] - s[1][1]) < 1e-9 ? 0 : 1;
  const axis = along(a);
  if (axis !== along(b)) return 0;
  const line = 1 - axis;
  const gap = Math.abs(a[0][line] - b[0][line]);
  if (gap < 1e-6 || gap > 0.3) return 0;
  const lo = Math.max(
    Math.min(a[0][axis], a[1][axis]),
    Math.min(b[0][axis], b[1][axis]),
  );
  const hi = Math.min(
    Math.max(a[0][axis], a[1][axis]),
    Math.max(b[0][axis], b[1][axis]),
  );
  return Math.max(0, hi - lo);
}
const segments = (points: readonly Point[]) =>
  points.slice(1).map((p, i) => [points[i], p] as [Point, Point]);

// The map at the widths it is drawn at (wide at 1280, the iPad bands at 744, the phone bands at 390 and 320), so
// names are laid at the size they show. The phone bands have too few lanes for every arrow to keep one of its own:
// their shared lanes, opposite-way lanes and lanes run one apart (a double stroke) are held to what they measure
// today, so they never grow.
const DRAWN = [
  [
    "wide at 1198 px",
    { kind: "wide" as const, widthPx: 1198 },
    { shared: 0, opposite: 0, beside: 0.5, captions: 0 },
  ],
  [
    "bands of 4 at 680 px",
    { kind: "bands" as const, columns: 4, widthPx: 680 },
    { shared: 0, opposite: 0, beside: 11.5, captions: 0 },
  ],
  [
    "bands of 2 at 361 px",
    { kind: "bands" as const, columns: 2, widthPx: 361 },
    { shared: 7.1, opposite: 1.75, beside: 25, captions: 0 },
  ],
  [
    "bands of 2 at 288 px",
    { kind: "bands" as const, columns: 2, widthPx: 288 },
    { shared: 10.75, opposite: 0, beside: 40.75, captions: 1 },
  ],
] as const;

describe.each(DRAWN)("arrows as drawn: %s", (_name, options, budget) => {
  const layout = layoutNodes(options);
  const routes = routeLinks(layout);

  it("never run through a name wider than its tile", () => {
    let wide = 0;
    for (const node of NODES) {
      const name = nameBox(layout, layout.nodes[node.id], node.label);
      if (!name) continue;
      wide++;
      for (const { link, points } of routes) {
        if (link.from === node.id || link.to === node.id) continue;
        for (const [a, b] of segments(points))
          expect(
            crosses(a, b, name),
            `${link.id} through the name ${node.label}`,
          ).toBe(false);
      }
    }
    if (options.widthPx < 400) expect(wide).toBeGreaterThan(0);
  });

  it("keeps lanes shared with other links within the budget, and links running opposite ways off one lane", () => {
    let shared = 0;
    let opposite = 0;
    let beside = 0;
    let pairs = 0;
    for (let i = 0; i < routes.length; i++)
      for (let j = i + 1; j < routes.length; j++) {
        pairs++;
        if (routes[i].bundle && routes[i].bundle === routes[j].bundle) continue;
        for (const a of segments(routes[i].points))
          for (const b of segments(routes[j].points)) {
            const lane = sharedLane(a, b);
            shared += lane.length;
            if (lane.opposite) opposite += lane.length;
            beside += besideLane(a, b);
          }
      }
    expect(pairs).toBeGreaterThan(LINKS.length);
    expect(shared).toBeLessThanOrEqual(budget.shared);
    expect(opposite).toBeLessThanOrEqual(budget.opposite);
    expect(beside).toBeLessThanOrEqual(budget.beside);
  });

  it("never run along a zone name's or group caption's row beside the words", () => {
    const labels = [
      ...layout.zones.map((z) => ({
        id: z.id,
        box: zoneLabelRect(z),
        r: z as Rect,
      })),
      ...layout.plates
        .filter((p) => p.drawn)
        .map((p) => ({ id: p.id, box: captionRect(p), r: p as Rect })),
    ];
    let read = 0;
    const along: string[] = [];
    for (const { link, points } of routes)
      for (const [a, b] of segments(points)) {
        if (Math.abs(a[1] - b[1]) > 1e-9) continue;
        read++;
        for (const { id, box, r } of labels) {
          const inRow = a[1] > box.minZ - 0.6 && a[1] < box.maxZ + 0.6;
          const lo = Math.max(r.minX, box.minX - 0.4);
          const hi = Math.min(r.maxX, box.maxX + 1.6);
          const run =
            Math.min(hi, Math.max(a[0], b[0])) -
            Math.max(lo, Math.min(a[0], b[0]));
          if (inRow && run > 0.3) along.push(`${link.id} along the ${id} name`);
        }
      }
    expect(along.length, along.join("; ")).toBeLessThanOrEqual(budget.captions);
    expect(read).toBeGreaterThan(0);
  });
});

describe("the card in the bands", () => {
  for (const [columns, widthPx] of [
    [4, 680],
    [2, 361],
  ] as const)
    it(`keeps every arrow's path when a card opens (${columns} a row), re-routing only one that would run under it`, () => {
      const shut = layoutNodes({ kind: "bands", columns, widthPx });
      const closed = routeLinks(shut);
      const depth = 4.5;
      let kept = 0;
      for (const node of NODES) {
        const layout = layoutNodes({
          kind: "bands",
          columns,
          widthPx,
          open: { id: node.id, depth },
        });
        const area = layout.open!.area;
        // the closed path, moved down with the ground opened under the tile's row
        const shift = layout.nodes[node.id].z - shut.nodes[node.id].z;
        const cut = nodeBox(shut, shut.nodes[node.id]).maxZ + 1e-6;
        routeLinks(layout).forEach((route, i) => {
          const moved = closed[i].points.map(
            ([x, z]) => [x, z + shift + (z > cut ? depth : 0)] as Point,
          );
          const under = segments(moved).some(([a, b]) => crosses(a, b, area));
          if (under) return;
          const same =
            route.points.length === moved.length &&
            route.points.every(
              (p, k) =>
                Math.abs(p[0] - moved[k][0]) < 1e-6 &&
                Math.abs(p[1] - moved[k][1]) < 1e-6,
            );
          expect(same, `${node.id} open: ${route.link.id} re-routed`).toBe(
            true,
          );
          kept++;
        });
      }
      expect(kept).toBeGreaterThan(NODES.length * LINKS.length * 0.8);
    });

  for (const columns of [4, 2])
    it(`opens ground under the tile's row (${columns} a row): it covers no tile, name or caption, and arrows go round it`, () => {
      const closed = layoutNodes({ kind: "bands", columns });
      const depth = 4.5;
      for (const node of NODES) {
        const layout = layoutNodes({
          kind: "bands",
          columns,
          open: { id: node.id, depth },
        });
        const area = layout.open!.area;
        expect(layout.open!.id).toBe(node.id);
        expect(area.maxZ - area.minZ).toBeCloseTo(depth, 9);
        // It starts under the tile's name.
        expect(area.minZ).toBeCloseTo(
          nodeBox(layout, layout.nodes[node.id]).maxZ,
          9,
        );
        for (const other of NODES)
          expect(
            overlaps(area, nodeBox(layout, layout.nodes[other.id])),
            `${node.id}: over ${other.id}`,
          ).toBe(false);
        for (const zone of layout.zones)
          expect(overlaps(area, zoneLabelRect(zone)), zone.id).toBe(false);
        for (const plate of layout.plates.filter((p) => p.drawn))
          expect(overlaps(area, captionRect(plate)), plate.id).toBe(false);
        // Inside its own band.
        const plate = layout.plates.find((p) => p.id === node.group)!;
        expect(within(area, plate)).toBe(true);
        // The map grows by the ground opened.
        expect(
          layout.bounds.maxZ -
            layout.bounds.minZ -
            (closed.bounds.maxZ - closed.bounds.minZ),
        ).toBeCloseTo(depth, 6);
        for (const { link, points } of routeLinks(layout))
          for (let i = 1; i < points.length; i++)
            expect(
              crosses(points[i - 1], points[i], area),
              `${node.id} open: ${link.id} under the card`,
            ).toBe(false);
      }
    });

  it("is as deep as the card it holds, with room round it", () => {
    const icon = 60;
    const k = Math.sin(elevation("bands"));
    const depth = openDepth(120, icon, "bands");
    expect(depth * (icon / ICON) * k).toBeCloseTo(120 + CARD_INSET * 2, 6);
    expect(openDepth(200, icon, "bands")).toBeGreaterThan(depth);
  });
});

describe("illustration textures", () => {
  it("are drawn at least as large as they show on screen, at any pixel ratio", () => {
    for (const px of [40, 61, 79, 96, 133])
      for (const ratio of [1, 1.5, 2, 3]) {
        const size = iconTextureSize(px, ratio);
        expect(size).toBeGreaterThanOrEqual(Math.min(1024, px * ratio));
        expect(size % 32).toBe(0);
      }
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
