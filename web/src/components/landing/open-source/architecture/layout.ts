// Layout and routing maths of the architecture map: no three.js here, so it is cheap to test and to read.
// x runs along the flow (left to right), z toward the viewer, y up. Tiles carry an illustration and the name under it;
// zones (Clients, Cloud, Providers) are boundaries on the ground; links are orthogonal arrows routed around everything
// they do not connect, the way an engineering team draws an architecture diagram.
import {
  GROUPS,
  LINKS,
  NODES,
  ZONES,
  type ArchLink,
  type ArchNode,
  type GroupId,
  type ZoneId,
} from "./services";

export type LayoutKind = "wide" | "bands";

/** Camera elevation by layout: the bands read best from higher up. */
export function elevation(kind: LayoutKind): number {
  return kind === "wide" ? 0.62 : 0.72;
}

/** Width of a tile and of the illustration on it, in world units; the tile's depth follows the camera so the drawing reads upright. */
export const TILE = { w: 2.4, h: 0.26, pad: 0.22, radius: 0.3 } as const;
export const ICON = 1.8;
/** Ground in front of a tile kept for its name. */
export const LABEL_D = 1.3;
export const LIFT_ON_HOVER = 0.3;
/** Height above the back edge of the stage that the view keeps clear. */
export const HEADROOM = 0.7;

const ROW_GAP = 0.7;
/** Bands only: rows and tiles sit far enough apart for an arrow lane between them. */
const BAND_ROW_GAP = 1.25;
const COL_GAP = 3.0;
/** Wide only: extra room between zones, so an arrow can run down between two boundaries without touching either. */
const WIDE_ZONE_GAP = 1.1;
const WIDE_FRONT_PAD = 1.35;
const BAND_COL_GAP = 1.7;
const PLATE_PAD = 0.5;
/** Strip along the back of a plate inside the Cloud that carries its group name. */
export const PLATE_LABEL = 1.0;
/** Bands only: a lane under a group's caption, so arrows coming down into the band's first row pass under the name. */
const BAND_LANE = 2.1;
const ZONE_PAD = 0.55;
/** Strip along the back of a zone that carries its name. */
export const ZONE_LABEL = 0.95;
/** Bands only: the lane between the plates and the Cloud boundary that long links run down. */
const GUTTER = 1.5;
const PLATE_GAP = 1.3;
const ZONE_GAP = 1.9;

/** Where a tile sits inside its band: phones (two a row) have their own order where it reads better. */
function bandOrder(node: ArchNode, columns: number): number {
  return (columns <= 2 ? node.phone : undefined) ?? node.band ?? node.row;
}

export function tileDepth(kind: LayoutKind): number {
  return ICON / Math.sin(elevation(kind)) + TILE.pad * 2;
}

export interface LayoutOptions {
  kind: LayoutKind;
  /** Tiles per row inside a band (bands only). */
  columns?: number;
  /** Bands only: ground opened under one tile's row, this deep, for its card, so the card covers nothing. */
  open?: { id: string; depth: number };
  /** Width of the card in px: names are laid at the size they are drawn, so arrows keep off a name wider than its tile. */
  widthPx?: number;
}

export interface Rect {
  minX: number;
  maxX: number;
  minZ: number;
  maxZ: number;
}

export interface Placed {
  id: string;
  /** Centre of the tile. */
  x: number;
  z: number;
}

export interface Plate extends Rect {
  id: GroupId;
  /** Drawn and captioned (groups inside the Cloud); a lone group's zone box stands for it. */
  drawn: boolean;
}

export interface Zone extends Rect {
  id: ZoneId;
  dashed: boolean;
}

export interface Layout {
  kind: LayoutKind;
  tileD: number;
  nodes: Record<string, Placed>;
  plates: Plate[];
  zones: Zone[];
  bounds: Rect;
  /** The ground opened for a card (bands): under the tile's name, across its band. */
  open?: { id: string; area: Rect };
  /** Screen px per world unit across the card, when its width is known. */
  pxPerUnit?: number;
  /** Names are drawn a type step smaller (a card under 400 px wide). */
  compact?: boolean;
  /** The same map with no card open: its arrows are kept when a card opens, so a reader never loses the line they follow. */
  closed?: Layout;
}

const captioned = (group: GroupId) =>
  ZONES.find((z) => z.groups.includes(group))!.groups.length > 1;

/** The ground a tile and its name take. */
export function nodeBox(layout: Pick<Layout, "tileD">, p: Placed): Rect {
  return {
    minX: p.x - TILE.w / 2,
    maxX: p.x + TILE.w / 2,
    minZ: p.z - layout.tileD / 2,
    maxZ: p.z + layout.tileD / 2 + LABEL_D,
  };
}

/** A name's pill as drawn: 12 px semibold, 8 px either side, at most 124 px or 1.7 tiles wide (ArchitectureDiagram). */
const NAME_CHAR_PX = 7.2;
const NAME_PAD_PX = 16;
/** Under 400 px wide (a card under this) names drop to 10 px with 4 px either side. */
export const COMPACT_BELOW_PX = 368;
export const COMPACT_NAME = { font: 10, line: 12, pad: 4 } as const;
const COMPACT_CHAR_PX = 6;
const COMPACT_PAD_PX = COMPACT_NAME.pad * 2;
export const isCompact = (widthPx: number | undefined) =>
  !!widthPx && widthPx < COMPACT_BELOW_PX;
/** Air kept between two names side by side, px. */
const NAME_GAP_PX = 6;

/** The widest a name may be drawn, px: the tile's width plus the lane beside it, and in the bands never past the next tile's name (it ends in an ellipsis). */
export function nameMaxPx(kind: LayoutKind, tilePx: number): number {
  const lane = Math.max(124, tilePx * 1.7);
  if (kind === "wide") return lane;
  const pitch = (tilePx * (TILE.w + BAND_COL_GAP)) / TILE.w;
  return Math.min(lane, pitch - NAME_GAP_PX);
}

/** The ground a tile's name takes when it is wider than its tile, at the card's scale; null when it fits the tile. */
export function nameBox(
  layout: Pick<Layout, "kind" | "tileD" | "pxPerUnit" | "compact">,
  p: Placed,
  label: string,
): Rect | null {
  const scale = layout.pxPerUnit;
  if (!scale) return null;
  const tilePx = TILE.w * scale;
  const px = Math.min(
    nameMaxPx(layout.kind, tilePx),
    layout.compact
      ? label.length * COMPACT_CHAR_PX + COMPACT_PAD_PX
      : label.length * NAME_CHAR_PX + NAME_PAD_PX,
  );
  if (px <= tilePx) return null;
  const half = px / scale / 2;
  return {
    minX: p.x - half,
    maxX: p.x + half,
    minZ: p.z + layout.tileD / 2,
    maxZ: p.z + layout.tileD / 2 + LABEL_D,
  };
}

/** The map's width across the screen through the whole orbit, in world units. */
function projectedWidth(bounds: Rect, kind: LayoutKind): number {
  const swing = Math.abs(orbit(0, true, kind).azimuth);
  return (
    (bounds.maxX - bounds.minX) * Math.cos(swing) +
    (bounds.maxZ - bounds.minZ) * Math.sin(swing)
  );
}

const union = (rects: Rect[]): Rect => ({
  minX: Math.min(...rects.map((r) => r.minX)),
  maxX: Math.max(...rects.map((r) => r.maxX)),
  minZ: Math.min(...rects.map((r) => r.minZ)),
  maxZ: Math.max(...rects.map((r) => r.maxZ)),
});

const grow = (r: Rect, x: number, back: number, front = back): Rect => ({
  minX: r.minX - x,
  maxX: r.maxX + x,
  minZ: r.minZ - back,
  maxZ: r.maxZ + front,
});

/** Wide: one column per group, flow left to right. Bands: one band per group, stacked top to bottom. */
export function layoutNodes(options: LayoutOptions): Layout {
  const kind = options.kind;
  const tileD = tileDepth(kind);
  const nodes: Record<string, Placed> = {};
  const columns = Math.max(1, options.columns ?? 2);
  const rowGap = kind === "wide" ? ROW_GAP : BAND_ROW_GAP;
  const rowPitch = tileD + LABEL_D + rowGap;

  if (kind === "wide") {
    const pitch = TILE.w + COL_GAP;
    for (const node of NODES) {
      const column = GROUPS.find((g) => g.id === node.group)!.column;
      const zone = ZONES.findIndex((z) => z.groups.includes(node.group));
      nodes[node.id] = {
        id: node.id,
        x: column * pitch + zone * WIDE_ZONE_GAP,
        z: node.row * rowPitch,
      };
    }
  } else {
    let cursor = 0;
    let previous: ZoneId | null = null;
    for (const group of GROUPS) {
      const zone = ZONES.find((z) => z.groups.includes(group.id))!;
      if (previous !== null)
        cursor += previous === zone.id ? PLATE_GAP : ZONE_GAP + ZONE_LABEL;
      else cursor += ZONE_LABEL;
      if (captioned(group.id)) cursor += PLATE_LABEL + BAND_LANE;
      cursor += PLATE_PAD;
      const members = NODES.filter((n) => n.group === group.id).sort(
        (a, b) => bandOrder(a, columns) - bandOrder(b, columns),
      );
      const rows = Math.ceil(members.length / columns);
      const openIndex = members.findIndex((n) => n.id === options.open?.id);
      const openRow = openIndex < 0 ? -1 : Math.floor(openIndex / columns);
      const opened = openRow < 0 ? 0 : options.open!.depth;
      members.forEach((node, index) => {
        const row = Math.floor(index / columns);
        const inRow = Math.min(columns, members.length - row * columns);
        const col = index % columns;
        nodes[node.id] = {
          id: node.id,
          x: (col - (inRow - 1) / 2) * (TILE.w + BAND_COL_GAP),
          z:
            cursor +
            tileD / 2 +
            row * rowPitch +
            (openRow >= 0 && row > openRow ? opened : 0),
        };
      });
      cursor += rows * rowPitch - rowGap + PLATE_PAD + opened;
      previous = zone.id;
    }
  }

  const base = { tileD };
  const openNode =
    kind === "bands" && options.open && nodes[options.open.id]
      ? NODES.find((n) => n.id === options.open!.id)!
      : null;
  const openTop = openNode ? nodeBox(base, nodes[openNode.id]).maxZ : 0;
  let plates: Plate[] = GROUPS.map((g) => {
    const boxes = NODES.filter((n) => n.group === g.id).map((n) =>
      nodeBox(base, nodes[n.id]),
    );
    if (openNode?.group === g.id)
      boxes.push({
        ...boxes[0],
        minZ: openTop,
        maxZ: openTop + options.open!.depth,
      });
    const drawn = captioned(g.id);
    return {
      id: g.id,
      drawn,
      ...grow(
        union(boxes),
        PLATE_PAD,
        PLATE_PAD +
          (drawn ? PLATE_LABEL + (kind === "bands" ? BAND_LANE : 0) : 0),
        PLATE_PAD,
      ),
    };
  });

  if (kind === "wide") {
    // The plates inside the Cloud line up top and bottom.
    const inner = union(plates.filter((p) => p.drawn));
    plates = plates.map((p) =>
      p.drawn ? { ...p, minZ: inner.minZ, maxZ: inner.maxZ } : p,
    );
  } else {
    const all = union(plates);
    plates = plates.map((p) => ({ ...p, minX: all.minX, maxX: all.maxX }));
  }

  let zones: Zone[] = ZONES.map((z) => {
    const members = plates.filter((p) => z.groups.includes(p.id));
    const side = kind === "bands" ? GUTTER : ZONE_PAD;
    // The wide map keeps a lane along the bottom of the Cloud, clear of both edges, for arrows that go round a group.
    const front = kind === "wide" ? WIDE_FRONT_PAD : ZONE_PAD;
    return {
      id: z.id,
      dashed: z.dashed,
      ...grow(union(members), side, ZONE_PAD + ZONE_LABEL, front),
    };
  });
  const all = union(zones);
  zones = zones.map((z) =>
    kind === "wide"
      ? { ...z, minZ: all.minZ, maxZ: all.maxZ }
      : { ...z, minX: all.minX, maxX: all.maxX },
  );

  const bounds = union(zones);
  const cx = (bounds.minX + bounds.maxX) / 2;
  const cz = (bounds.minZ + bounds.maxZ) / 2;
  const shiftRect = <T extends Rect>(r: T): T => ({
    ...r,
    minX: r.minX - cx,
    maxX: r.maxX - cx,
    minZ: r.minZ - cz,
    maxZ: r.maxZ - cz,
  });
  const shifted: Record<string, Placed> = {};
  for (const [id, p] of Object.entries(nodes))
    shifted[id] = { id, x: p.x - cx, z: p.z - cz };
  const plateOf = (id: GroupId) => plates.find((p) => p.id === id)!;
  const pxPerUnit =
    options.widthPx && options.widthPx > 0
      ? (options.widthPx * 0.97) / projectedWidth(bounds, kind)
      : undefined;
  return {
    kind,
    tileD,
    nodes: shifted,
    plates: plates.map(shiftRect),
    zones: zones.map(shiftRect),
    bounds: shiftRect(bounds),
    pxPerUnit,
    compact: isCompact(options.widthPx),
    closed: openNode ? layoutNodes({ ...options, open: undefined }) : undefined,
    open: openNode
      ? {
          id: openNode.id,
          area: shiftRect({
            minX: plateOf(openNode.group).minX,
            maxX: plateOf(openNode.group).maxX,
            minZ: openTop,
            maxZ: openTop + options.open!.depth,
          }),
        }
      : undefined,
  };
}

/** Tiles per band row for a container this wide (px). */
export function layoutFor(widthPx: number, viewportPx: number): LayoutOptions {
  if (viewportPx >= 1024 && widthPx >= 900) return { kind: "wide" };
  return { kind: "bands", columns: widthPx >= 600 ? 4 : 2 };
}

// ---------------------------------------------------------------------------------------------------------------------
// Routing: every link is an orthogonal path on a grid. Tiles and names it does not connect are walls, and so is every
// group it does not connect, so no arrow runs across a group it has nothing to do with; long links take the lanes
// between plates and zones. Ports are spread along a side when several links share it.

export type Side = "left" | "right" | "back" | "front";
export type Point = readonly [number, number];

export interface Route {
  link: ArchLink;
  /** Corners from the source tile's edge to the target tile's edge, x and z. */
  points: Point[];
  fromSide: Side;
  toSide: Side;
  /** Links that share an end and run as one trunk from it carry the same bundle. */
  bundle?: string;
}

const GRID = 0.25;
const WALL_PAD = 0.3;
/** Bands: arrows keep a little further off tiles, where lanes are short. */
const BAND_WALL_PAD = 0.45;
/** How close (world units across the screen) an arrow may run beside a zone's outline and a plate's edge. */
export const ZONE_CLEAR = 0.4;
export const PLATE_CLEAR = 0.25;
/** How far arrows keep from a zone name or a group caption. */
export const LABEL_CLEAR = 0.4;
/** How far past a zone name or group caption its row stays clear of arrows running along it. */
const STRIP_RUN = 1.6;
/** A step along a lane its own bundle already takes costs this share of a free one. */
const TRUNK = 0.6;
const PORT_OUT = 0.5;
const SLOT = 0.5;
const EDGE_GAP = 0.05;
const TURN = 2.5;
const OVERLAP = 6;
const CROSS = 1.5;
/** A step beside another arrow's lane (one grid cell over, the same way). */
const NEAR = 0.5;
/** Rounds of rip-up and reroute after the first pass. */
const REROUTE_ROUNDS = 3;

const DIRS: readonly Point[] = [
  [1, 0],
  [-1, 0],
  [0, 1],
  [0, -1],
];
const OUTWARD: Record<Side, number> = { right: 0, left: 1, front: 2, back: 3 };
const SIDES: readonly Side[] = ["left", "right", "back", "front"];
/** Headings a route may arrive at a port with: straight in, or along the side (it then turns in to the tile). */
const arrivals = (side: Side): number[] =>
  [0, 1, 2, 3].filter((d) => d !== OUTWARD[side]);

interface Grid {
  x0: number;
  z0: number;
  nx: number;
  nz: number;
}

const inside = (r: Rect, x: number, z: number) =>
  x > r.minX && x < r.maxX && z > r.minZ && z < r.maxZ;

/** Where a port on `side` of a node sits, `offset` along the side from its middle. */
function portOf(
  layout: Layout,
  id: string,
  side: Side,
  offset: number,
): { port: Point; edge: Point } {
  const p = layout.nodes[id];
  const box = nodeBox(layout, p);
  const snap = (v: number) => Math.round(v / GRID) * GRID;
  // A port snaps outward, so the straight run into the tile is never shorter than PORT_OUT.
  const out = (v: number, sign: number) =>
    (sign > 0 ? Math.ceil(v / GRID - 1e-9) : Math.floor(v / GRID + 1e-9)) *
    GRID;
  switch (side) {
    case "left":
    case "right": {
      const z = snap(p.z + offset);
      const sign = side === "left" ? -1 : 1;
      const edgeX = side === "left" ? box.minX : box.maxX;
      return {
        port: [out(edgeX + sign * PORT_OUT, sign), z],
        edge: [edgeX + sign * EDGE_GAP, z],
      };
    }
    case "back":
    case "front": {
      const x = snap(p.x + offset);
      const sign = side === "back" ? -1 : 1;
      const edgeZ = side === "back" ? box.minZ : box.maxZ;
      return {
        port: [x, out(edgeZ + sign * PORT_OUT, sign)],
        edge: [x, edgeZ + sign * EDGE_GAP],
      };
    }
  }
}

/** Half the usable length of a side, so spread ports stay on the tile. */
function sideReach(layout: Layout, side: Side): number {
  return side === "left" || side === "right"
    ? layout.tileD / 2 - 0.35
    : TILE.w / 2 - 0.35;
}

/** World width a caption of this many characters takes (12 px semibold at the map's scale), with room either side. */
const textWidth = (text: string) => text.length * 0.19 + 0.5;

/** The ground a zone's name takes, at the top-left of its box; arrows keep off it. */
export function zoneLabelRect(zone: Zone): Rect {
  const label = ZONES.find((z) => z.id === zone.id)!.label;
  return {
    minX: zone.minX + 0.3,
    maxX: zone.minX + 0.45 + textWidth(label),
    minZ: zone.minZ + 0.1,
    maxZ: zone.minZ + 1.05,
  };
}

/** The ground a group's caption takes, at the top-left of its plate inside the Cloud; arrows keep off it. */
export function captionRect(plate: Plate): Rect {
  const label = GROUPS.find((g) => g.id === plate.id)!.label;
  return {
    minX: plate.minX + 0.3,
    maxX: plate.minX + 0.45 + textWidth(label),
    minZ: plate.minZ + 0.2,
    maxZ: plate.minZ + PLATE_LABEL + 0.25,
  };
}

function walls(
  layout: Layout,
  link: ArchLink,
  card: boolean,
  names: boolean,
): Rect[] {
  const ends = new Set([link.from, link.to]);
  const groups = new Set(
    NODES.filter((n) => ends.has(n.id)).map((n) => n.group),
  );
  const pad = layout.kind === "wide" ? WALL_PAD : BAND_WALL_PAD;
  const out: Rect[] = [];
  for (const node of NODES) {
    out.push(grow(nodeBox(layout, layout.nodes[node.id]), pad, pad));
    // a name wider than its tile is a wall too, so no arrow runs through its letters
    const name = names
      ? nameBox(layout, layout.nodes[node.id], node.label)
      : null;
    if (name) out.push(grow(name, pad, 0, pad));
  }
  for (const plate of layout.plates) {
    if (!groups.has(plate.id)) out.push(grow(plate, 0.1, 0.1));
    if (plate.drawn)
      out.push(grow(captionRect(plate), LABEL_CLEAR, LABEL_CLEAR * 1.5));
  }
  for (const zone of layout.zones)
    out.push(grow(zoneLabelRect(zone), LABEL_CLEAR, LABEL_CLEAR * 1.5));
  // The card opened in the bands lies on this ground: arrows go round it.
  if (card && layout.open) out.push(layout.open.area);
  return out;
}

/**
 * Cells an arrow may cross but never run along: close to a zone's outline or a plate's edge, a line beside the
 * boundary merges with it. `alongX` forbids moves along x (beside an edge that runs along x), `alongZ` moves along z.
 */
function boundaryMasks(
  layout: Layout,
  grid: Grid,
  toPoint: (c: [number, number]) => Point,
): { alongX: Uint8Array; alongZ: Uint8Array } {
  const k = Math.sin(elevation(layout.kind));
  const alongX = new Uint8Array(grid.nx * grid.nz);
  const alongZ = new Uint8Array(grid.nx * grid.nz);
  const strips: { label: Rect; r: Rect }[] = [
    ...layout.zones.map((r) => ({ label: zoneLabelRect(r), r })),
    ...layout.plates
      .filter((p) => p.drawn)
      .map((r) => ({ label: captionRect(r), r })),
  ];
  const edges: { r: Rect; clear: number }[] = [
    ...layout.zones.map((r) => ({ r, clear: ZONE_CLEAR })),
    ...layout.plates
      .filter((p) => p.drawn)
      .map((r) => ({ r, clear: PLATE_CLEAR })),
  ];
  for (let j = 0; j < grid.nz; j++)
    for (let i = 0; i < grid.nx; i++) {
      const [x, z] = toPoint([i, j]);
      for (const { r, clear } of edges) {
        const cz = clear / k;
        const nearV =
          (Math.abs(x - r.minX) < clear || Math.abs(x - r.maxX) < clear) &&
          z > r.minZ - cz &&
          z < r.maxZ + cz;
        const nearH =
          (Math.abs(z - r.minZ) < cz || Math.abs(z - r.maxZ) < cz) &&
          x > r.minX - clear &&
          x < r.maxX + clear;
        if (nearV) alongZ[j * grid.nx + i] = 1;
        if (nearH) alongX[j * grid.nx + i] = 1;
      }
      // a zone name or group caption owns its row beside the words: arrows cross it, never run along it there
      for (const { label, r } of strips)
        if (
          z > label.minZ - LABEL_CLEAR * 1.5 &&
          z < label.maxZ + LABEL_CLEAR * 1.5 &&
          x > Math.max(r.minX, label.minX - LABEL_CLEAR) &&
          x < Math.min(r.maxX, label.maxX + STRIP_RUN)
        )
          alongX[j * grid.nx + i] = 1;
    }
  return { alongX, alongZ };
}

interface Search {
  starts: { cell: [number, number]; dir: number; cost: number; side: Side }[];
  goals: {
    cell: [number, number];
    dir: number;
    side: Side;
    cost?: number;
    settled?: boolean;
  }[];
}

interface Costs {
  blocked: Uint8Array;
  alongX: Uint8Array | null;
  alongZ: Uint8Array | null;
  /** Lanes taken by other arrows, per cell and axis. */
  usage: Uint16Array;
  /** Lanes taken by arrows of this one's bundle: shared freely, and a little cheaper, so a bundle runs as one trunk. */
  own: Uint16Array | null;
  zCost: number;
}

/** A* over grid cells and headings; returns the cells walked and the sides used. */
function search(
  grid: Grid,
  costs: Costs,
  spec: Search,
): { cells: [number, number][]; from: Side; to: Side } | null {
  const { nx, nz } = grid;
  const { blocked, usage, own, zCost, alongX, alongZ } = costs;
  const states = nx * nz * 4;
  const g = new Float64Array(states).fill(Infinity);
  const prev = new Int32Array(states).fill(-1);
  const startSide = new Int8Array(states).fill(-1);
  const goalAt = new Map<number, Search["goals"][number]>();
  for (const goal of spec.goals)
    goalAt.set((goal.cell[1] * nx + goal.cell[0]) * 4 + goal.dir, goal);
  const h = (i: number, j: number) =>
    Math.min(
      ...spec.goals.map(
        (t) =>
          (Math.abs(t.cell[0] - i) + Math.abs(t.cell[1] - j) * zCost) *
          GRID *
          TRUNK,
      ),
    );
  // A binary heap of [f, state].
  const heap: [number, number][] = [];
  const push = (item: [number, number]) => {
    heap.push(item);
    let k = heap.length - 1;
    while (k > 0) {
      const parent = (k - 1) >> 1;
      if (heap[parent][0] <= heap[k][0]) break;
      [heap[parent], heap[k]] = [heap[k], heap[parent]];
      k = parent;
    }
  };
  const pop = (): [number, number] => {
    const top = heap[0];
    const last = heap.pop()!;
    if (heap.length) {
      heap[0] = last;
      let k = 0;
      for (;;) {
        const l = k * 2 + 1;
        const r = l + 1;
        let m = k;
        if (l < heap.length && heap[l][0] < heap[m][0]) m = l;
        if (r < heap.length && heap[r][0] < heap[m][0]) m = r;
        if (m === k) break;
        [heap[m], heap[k]] = [heap[k], heap[m]];
        k = m;
      }
    }
    return top;
  };
  spec.starts.forEach((s, index) => {
    const [i, j] = s.cell;
    const state = (j * nx + i) * 4 + s.dir;
    if (s.cost < g[state]) {
      g[state] = s.cost;
      startSide[state] = index;
      push([s.cost + h(i, j), state]);
    }
  });
  while (heap.length) {
    const [fScore, state] = pop();
    const cell = state >> 2;
    const dir = state & 3;
    const i = cell % nx;
    const j = (cell - i) / nx;
    if (fScore - h(i, j) > g[state] + 1e-9) continue;
    const goal = goalAt.get(state);
    if (goal && (goal.cost ?? 0) > 0 && !goal.settled) {
      // A goal with a cost is reached only once that cost is paid: requeue it.
      goal.settled = true;
      g[state] += goal.cost!;
      push([g[state] + h(i, j), state]);
      continue;
    }
    if (goal) {
      const cells: [number, number][] = [];
      let k = state;
      let first = state;
      while (k !== -1) {
        const c = k >> 2;
        cells.push([c % nx, Math.floor(c / nx)]);
        first = k;
        k = prev[k];
      }
      cells.reverse();
      return {
        cells,
        from: spec.starts[startSide[first]].side,
        to: goal.side,
      };
    }
    for (let d = 0; d < 4; d++) {
      if ((d ^ 1) === dir) continue;
      const ni = i + DIRS[d][0];
      const nj = j + DIRS[d][1];
      if (ni < 0 || nj < 0 || ni >= nx || nj >= nz) continue;
      const ncell = nj * nx + ni;
      if (blocked[ncell]) continue;
      const axis = d < 2 ? 0 : 1;
      const along = axis === 0 ? alongX : alongZ;
      if (along && (along[cell] || along[ncell])) continue;
      const mine = own ? own[ncell * 2 + axis] : 0;
      const minecross = own ? own[ncell * 2 + (1 - axis)] : 0;
      const others = usage[ncell * 2 + axis] - mine;
      const across = usage[ncell * 2 + (1 - axis)] - minecross;
      // another arrow one lane over, running the same way, reads as a double stroke
      let near = 0;
      for (const side of [-1, 1]) {
        const si = axis === 0 ? ni : ni + side;
        const sj = axis === 0 ? nj + side : nj;
        if (si < 0 || sj < 0 || si >= nx || sj >= nz) continue;
        const c = (sj * nx + si) * 2 + axis;
        near += usage[c] - (own ? own[c] : 0);
      }
      const step =
        GRID * (axis === 0 ? 1 : zCost) * (mine > 0 ? TRUNK : 1) +
        (d !== dir ? TURN : 0) +
        others * OVERLAP +
        across * CROSS +
        near * NEAR;
      const next = ncell * 4 + d;
      const cost = g[state] + step;
      if (cost < g[next]) {
        g[next] = cost;
        prev[next] = state;
        startSide[next] = startSide[state];
        push([cost + h(ni, nj), next]);
      }
    }
  }
  return null;
}

/** Keeps only the corners of a walk of grid cells. */
function corners(points: Point[]): Point[] {
  const out: Point[] = [];
  for (const p of points) {
    const last = out[out.length - 1];
    if (
      last &&
      Math.abs(last[0] - p[0]) < 1e-9 &&
      Math.abs(last[1] - p[1]) < 1e-9
    )
      continue;
    if (out.length >= 2) {
      const a = out[out.length - 2];
      const b = out[out.length - 1];
      const straight =
        (Math.abs(a[0] - b[0]) < 1e-9 && Math.abs(b[0] - p[0]) < 1e-9) ||
        (Math.abs(a[1] - b[1]) < 1e-9 && Math.abs(b[1] - p[1]) < 1e-9);
      if (straight) out[out.length - 1] = p;
      else out.push(p);
    } else out.push(p);
  }
  return out;
}

/** The sides an end may use: an arrowhead never points up into a tile's name from below it. */
function sidesFor(link: ArchLink, end: "from" | "to"): readonly Side[] {
  const headed = end === "to" || link.both === true;
  return headed ? SIDES.filter((s) => s !== "front") : SIDES;
}

/** Does the segment a-b pass through the inside of a rect (not just touch it)? */
function crossesRect(a: Point, b: Point, r: Rect): boolean {
  const minX = Math.min(a[0], b[0]);
  const maxX = Math.max(a[0], b[0]);
  const minZ = Math.min(a[1], b[1]);
  const maxZ = Math.max(a[1], b[1]);
  return (
    maxX > r.minX + 1e-6 &&
    minX < r.maxX - 1e-6 &&
    maxZ > r.minZ + 1e-6 &&
    minZ < r.maxZ - 1e-6
  );
}

/**
 * Every link as an orthogonal arrow. With a card open in the bands, each arrow keeps the path it has with the card
 * closed (moved down with the ground opened under the tile's row), so opening a card never re-routes the map; only
 * an arrow whose path would run under the card is routed again, round it.
 */
export function routeLinks(layout: Layout): Route[] {
  const closed = layout.closed;
  if (!layout.open || !closed) return routeAll(layout);
  const id = layout.open.id;
  const depth = layout.open.area.maxZ - layout.open.area.minZ;
  const dx = layout.nodes[id].x - closed.nodes[id].x;
  const above = layout.nodes[id].z - closed.nodes[id].z;
  const cut = nodeBox(closed, closed.nodes[id]).maxZ;
  const move = (p: Point): Point => [
    p[0] + dx,
    p[1] + above + (p[1] > cut + 1e-6 ? depth : 0),
  ];
  const keep = new Map<string, Route>();
  for (const route of routeAll(closed)) {
    const points = route.points.map(move);
    const under = points.some(
      (p, i) => i > 0 && crossesRect(points[i - 1], p, layout.open!.area),
    );
    if (!under) keep.set(route.link.id, { ...route, points });
  }
  return routeAll(layout, keep);
}

function routeAll(layout: Layout, keep?: Map<string, Route>): Route[] {
  const margin = 0;
  const grid: Grid = {
    x0: Math.floor((layout.bounds.minX - margin) / GRID) * GRID,
    z0: Math.floor((layout.bounds.minZ - margin) / GRID) * GRID,
    nx: 0,
    nz: 0,
  };
  grid.nx = Math.ceil((layout.bounds.maxX + margin - grid.x0) / GRID) + 1;
  grid.nz = Math.ceil((layout.bounds.maxZ + margin - grid.z0) / GRID) + 1;
  const toCell = (p: Point): [number, number] => [
    Math.round((p[0] - grid.x0) / GRID),
    Math.round((p[1] - grid.z0) / GRID),
  ];
  const toPoint = (c: [number, number]): Point => [
    grid.x0 + c[0] * GRID,
    grid.z0 + c[1] * GRID,
  ];
  const zCost = Math.sin(elevation(layout.kind));
  const blockedFor = (link: ArchLink, card: boolean, names: boolean) => {
    const rects = walls(layout, link, card, names);
    const blocked = new Uint8Array(grid.nx * grid.nz);
    for (let j = 0; j < grid.nz; j++)
      for (let i = 0; i < grid.nx; i++) {
        const [x, z] = toPoint([i, j]);
        if (rects.some((r) => inside(r, x, z))) blocked[j * grid.nx + i] = 1;
      }
    return blocked;
  };
  const blockedCache = new Map<string, Uint8Array>();
  const blockedOf = (link: ArchLink, card = true, names = true) => {
    const key = `${link.id}:${card}:${names}`;
    if (!blockedCache.has(key))
      blockedCache.set(key, blockedFor(link, card, names));
    return blockedCache.get(key)!;
  };
  const masks = boundaryMasks(layout, grid, toPoint);

  // First pass: which side each end uses, with free mid-side ports and a nudge toward the sides facing each other.
  const empty = new Uint16Array(grid.nx * grid.nz * 2);
  // Links leave along the flow (left to right on the wide map, down the bands), except inside one group.
  const groupOfNode = (id: string) => NODES.find((n) => n.id === id)!.group;
  const facing = (from: string, to: string, side: Side) => {
    const a = layout.nodes[from];
    const b = layout.nodes[to];
    const dx = b.x - a.x;
    const dz = b.z - a.z;
    const toward =
      side === "right"
        ? dx
        : side === "left"
          ? -dx
          : side === "front"
            ? dz
            : -dz;
    const across = side === "left" || side === "right" ? "x" : "z";
    const flow =
      groupOfNode(from) === groupOfNode(to)
        ? layout.kind === "wide"
          ? "z"
          : "x"
        : layout.kind === "wide"
          ? "x"
          : "z";
    return (toward > 0.5 ? 0 : 4) + (across === flow ? 0 : 4);
  };
  // Routing gives way in this order when a strict rule leaves no path: first the boundaries and caption rows, then
  // the names wider than their tiles, and last the card's ground.
  const tries = [
    { card: true, edges: true, names: true },
    { card: true, edges: false, names: true },
    { card: true, edges: false, names: false },
    {
      card: false,
      edges: false,
      names: false,
    },
  ];
  const sides = new Map<string, { from: Side; to: Side }>();
  for (const link of LINKS) {
    const spec = (): Search => {
      const out: Search = { starts: [], goals: [] };
      for (const side of sidesFor(link, "from")) {
        const { port } = portOf(layout, link.from, side, 0);
        out.starts.push({
          cell: toCell(port),
          dir: OUTWARD[side],
          cost: facing(link.from, link.to, side),
          side,
        });
      }
      for (const side of sidesFor(link, "to")) {
        const end = portOf(layout, link.to, side, 0).port;
        for (const dir of arrivals(side))
          out.goals.push({
            cell: toCell(end),
            dir,
            side,
            cost: facing(link.to, link.from, side),
          });
      }
      return out;
    };
    let found = null;
    for (const t of tries) {
      found = search(
        grid,
        {
          blocked: blockedOf(link, t.card, t.names),
          alongX: t.edges ? masks.alongX : null,
          alongZ: t.edges ? masks.alongZ : null,
          usage: empty,
          own: null,
          zCost,
        },
        spec(),
      );
      if (found) break;
    }
    if (!found) throw new Error(`No route for ${link.id}`);
    sides.set(link.id, { from: found.from, to: found.to });
  }
  for (const [id, route] of keep ?? [])
    sides.set(id, { from: route.fromSide, to: route.toSide });

  // Bundles: links of one kind that share an end and the side they use there leave (or arrive) through one port and
  // run as one trunk until they part, the way a bus is drawn; the larger of a link's two possible bundles wins.
  const endKey = (link: ArchLink, end: "from" | "to") => {
    const s = sides.get(link.id)!;
    return `${end === "from" ? link.from : link.to}:${s[end]}:${link.kind}:${end}`;
  };
  const members = new Map<string, string[]>();
  for (const link of LINKS)
    for (const end of ["from", "to"] as const) {
      const key = endKey(link, end);
      members.set(key, [...(members.get(key) ?? []), link.id]);
    }
  const bundleOf = new Map<string, { key: string; end: "from" | "to" }>();
  for (const link of LINKS) {
    const best = (["from", "to"] as const)
      .map((end) => ({ end, key: endKey(link, end) }))
      .filter(({ key }) => members.get(key)!.length > 1)
      .sort(
        (a, b) => members.get(b.key)!.length - members.get(a.key)!.length,
      )[0];
    if (best) bundleOf.set(link.id, best);
  }
  // A bundle needs two members that chose it.
  const chosen = new Map<string, number>();
  for (const b of bundleOf.values())
    chosen.set(b.key, (chosen.get(b.key) ?? 0) + 1);
  for (const [id, b] of bundleOf)
    if (chosen.get(b.key)! < 2) bundleOf.delete(id);

  // Ports along a shared side are spread in the order of the far ends, so the arrows fan out without crossing; a
  // bundle takes one port.
  const offsets = new Map<string, number>();
  const bySide = new Map<string, { keys: string[]; along: number }[]>();
  for (const link of LINKS) {
    const s = sides.get(link.id)!;
    for (const [end, other, side, which] of [
      [link.from, link.to, s.from, "from"],
      [link.to, link.from, s.to, "to"],
    ] as const) {
      const o = layout.nodes[other];
      const along = side === "left" || side === "right" ? o.z : o.x;
      const k = `${end}:${side}`;
      const list = bySide.get(k) ?? [];
      const bundle = bundleOf.get(link.id);
      const key = `${link.id}:${which}`;
      const shared =
        bundle?.end === which
          ? list.find((item) => item.keys[0].startsWith(`@${bundle.key}`))
          : undefined;
      if (shared) {
        shared.keys.push(key);
        shared.along =
          (shared.along * (shared.keys.length - 2) + along) /
          (shared.keys.length - 1);
      } else
        list.push({
          keys: bundle?.end === which ? [`@${bundle.key}`, key] : [key],
          along,
        });
      bySide.set(k, list);
    }
  }
  for (const [k, list] of bySide) {
    const side = k.split(":")[1] as Side;
    list.sort((a, b) => a.along - b.along);
    const reach = sideReach(layout, side);
    const step = Math.min(
      SLOT * 2,
      list.length > 1 ? (reach * 2) / (list.length - 1) : 0,
    );
    list.forEach((item, index) => {
      const offset = (index - (list.length - 1) / 2) * Math.max(SLOT, step);
      for (const key of item.keys) offsets.set(key, offset);
    });
  }

  // Second pass: the real routes, shortest first, each avoiding the lanes the earlier ones took (its own bundle's lanes
  // excepted).
  const usage = new Uint16Array(grid.nx * grid.nz * 2);
  const bundleUsage = new Map<string, Uint16Array>();
  const span = (l: ArchLink) =>
    Math.abs(layout.nodes[l.from].x - layout.nodes[l.to].x) +
    Math.abs(layout.nodes[l.from].z - layout.nodes[l.to].z);
  const order = [...LINKS].sort((a, b) => span(a) - span(b));
  const routes = new Map<string, Route>();
  // the arrows kept from the closed map take their lanes first
  for (const [id, route] of keep ?? []) {
    routes.set(id, route);
    const own = route.bundle
      ? (bundleUsage.get(route.bundle) ??
        new Uint16Array(grid.nx * grid.nz * 2))
      : null;
    if (route.bundle && own) bundleUsage.set(route.bundle, own);
    for (let k = 1; k < route.points.length; k++) {
      const a = toCell(route.points[k - 1]);
      const b = toCell(route.points[k]);
      const axis = a[1] === b[1] ? 0 : 1;
      const n = Math.max(Math.abs(b[0] - a[0]), Math.abs(b[1] - a[1]));
      for (let t = 0; t <= n; t++) {
        const i = a[0] + Math.sign(b[0] - a[0]) * t;
        const j = a[1] + Math.sign(b[1] - a[1]) * t;
        if (i < 0 || j < 0 || i >= grid.nx || j >= grid.nz) continue;
        usage[(j * grid.nx + i) * 2 + axis] += 1;
        if (own) own[(j * grid.nx + i) * 2 + axis] += 1;
      }
    }
  }
  const ownOf = (link: ArchLink) => {
    const bundle = bundleOf.get(link.id)?.key;
    if (bundle && !bundleUsage.has(bundle))
      bundleUsage.set(bundle, new Uint16Array(grid.nx * grid.nz * 2));
    return { bundle, own: bundle ? bundleUsage.get(bundle)! : null };
  };
  const walked = new Map<string, [number, number][]>();
  // Lay a path's lanes down (sign 1) or take them up (sign -1).
  const paint = (link: ArchLink, cells: [number, number][], sign: 1 | -1) => {
    const { own } = ownOf(link);
    for (let k = 1; k < cells.length; k++) {
      const [i0, j0] = cells[k - 1];
      const [i1, j1] = cells[k];
      const axis = j0 === j1 ? 0 : 1;
      for (const [i, j] of [
        [i0, j0],
        [i1, j1],
      ]) {
        usage[(j * grid.nx + i) * 2 + axis] += sign;
        if (own) own[(j * grid.nx + i) * 2 + axis] += sign;
      }
    }
  };
  // What a path costs in lanes other arrows (outside its own bundle) hold: lanes run the opposite way, the same way,
  // and the lane beside.
  const crowding = (link: ArchLink, points: Point[]) => {
    const bundle = bundleOf.get(link.id)?.key;
    let opposite = 0;
    let shared = 0;
    let beside = 0;
    for (const [id, other] of routes) {
      if (id === link.id) continue;
      if (bundle && other.bundle === bundle) continue;
      for (let i = 1; i < points.length; i++)
        for (let j = 1; j < other.points.length; j++) {
          const a = [points[i - 1], points[i]] as const;
          const b = [other.points[j - 1], other.points[j]] as const;
          const axis = Math.abs(a[0][1] - a[1][1]) < 1e-9 ? 0 : 1;
          if (axis !== (Math.abs(b[0][1] - b[1][1]) < 1e-9 ? 0 : 1)) continue;
          const gap = Math.abs(a[0][1 - axis] - b[0][1 - axis]);
          if (gap > 0.3) continue;
          const lo = Math.max(
            Math.min(a[0][axis], a[1][axis]),
            Math.min(b[0][axis], b[1][axis]),
          );
          const hi = Math.min(
            Math.max(a[0][axis], a[1][axis]),
            Math.max(b[0][axis], b[1][axis]),
          );
          const length = Math.max(0, hi - lo);
          if (gap < 1e-6) {
            shared += length;
            if (
              Math.sign(a[1][axis] - a[0][axis]) !==
              Math.sign(b[1][axis] - b[0][axis])
            )
              opposite += length;
          } else beside += length;
        }
    }
    return [opposite, shared, beside] as const;
  };
  const routeOne = (link: ArchLink) => {
    const s = sides.get(link.id)!;
    const { own } = ownOf(link);
    const attempt = (spread: boolean, t: (typeof tries)[number]) => {
      const a = portOf(
        layout,
        link.from,
        s.from,
        spread ? (offsets.get(`${link.id}:from`) ?? 0) : 0,
      );
      const b = portOf(
        layout,
        link.to,
        s.to,
        spread ? (offsets.get(`${link.id}:to`) ?? 0) : 0,
      );
      const found = search(
        grid,
        {
          blocked: blockedOf(link, t.card, t.names),
          alongX: t.edges ? masks.alongX : null,
          alongZ: t.edges ? masks.alongZ : null,
          usage,
          own,
          zCost,
        },
        {
          starts: [
            {
              cell: toCell(a.port),
              dir: OUTWARD[s.from],
              cost: 0,
              side: s.from,
            },
          ],
          goals: arrivals(s.to).map((dir) => ({
            cell: toCell(b.port),
            dir,
            side: s.to,
          })),
        },
      );
      return found ? { a, b, found } : null;
    };
    // A spread port that lands in a wall falls back to the middle of its side; a strict rule that leaves no path
    // gives way.
    let done = null;
    for (const t of tries) {
      done = attempt(true, t) ?? attempt(false, t);
      if (done) break;
    }
    if (!done) throw new Error(`No route for ${link.id}`);
    const { a, b, found } = done;
    return {
      cells: found.cells,
      route: {
        link,
        fromSide: s.from,
        toSide: s.to,
        bundle: bundleOf.get(link.id)?.key,
        points: corners([a.edge, ...found.cells.map(toPoint), b.edge]),
      } as Route,
    };
  };
  for (const link of order) {
    if (routes.has(link.id)) continue;
    const { route, cells } = routeOne(link);
    paint(link, cells, 1);
    walked.set(link.id, cells);
    routes.set(link.id, route);
  }
  // Rip up and reroute: an arrow laid early could not see the lanes later ones would take. Each, taken up in turn and
  // laid again among all the others, stays on its new path only when that leaves it in fewer shared lanes.
  for (let round = 0; round < REROUTE_ROUNDS; round++) {
    let changed = false;
    for (const link of [...order].reverse()) {
      const before = walked.get(link.id);
      if (!before) continue;
      const current = routes.get(link.id)!;
      paint(link, before, -1);
      const again = routeOne(link);
      const was = crowding(link, current.points);
      const now = crowding(link, again.route.points);
      const better =
        now[0] < was[0] ||
        (now[0] === was[0] &&
          (now[1] < was[1] || (now[1] === was[1] && now[2] < was[2])));
      const kept = better ? again : { cells: before, route: current };
      paint(link, kept.cells, 1);
      if (better) {
        walked.set(link.id, again.cells);
        routes.set(link.id, again.route);
        changed = true;
      }
    }
    if (!changed) break;
  }
  return LINKS.map((l) => routes.get(l.id)!);
}

/** Length of a polyline measured on screen: depth counts by the camera's foreshortening. */
export function screenLength(
  points: readonly Point[],
  kind: LayoutKind,
): number {
  const k = Math.sin(elevation(kind));
  let length = 0;
  for (let i = 1; i < points.length; i++)
    length += Math.hypot(
      points[i][0] - points[i - 1][0],
      (points[i][1] - points[i - 1][1]) * k,
    );
  return length;
}

// ---------------------------------------------------------------------------------------------------------------------
// Light along the arrows, the camera and the card.

/** Spacing of the light pulses along an arrow, in world units, and the phase gained per full scroll through the card. */
export const FLOW = { spacing: 3.4, scrollPhase: 7, idlePerSecond: 0.16 };

/** 0 when the card's top meets the bottom of the viewport, 1 when its bottom leaves the top. */
export function sectionProgress(
  top: number,
  height: number,
  viewport: number,
): number {
  const span = viewport + height;
  if (span <= 0) return 0;
  return Math.min(1, Math.max(0, (viewport - top) / span));
}

/** The phase of every pulse train: scroll moves it; with motion on, time moves it gently when the page is still. */
export function flowPhase(
  progress: number,
  seconds: number,
  motion: boolean,
): number {
  return (
    progress * FLOW.scrollPhase + (motion ? seconds * FLOW.idlePerSecond : 0)
  );
}

/** The camera drifts a little as the card scrolls through the screen. Reduced motion holds the middle. */
export function orbit(
  progress: number,
  motion: boolean,
  kind: LayoutKind = "wide",
): { azimuth: number; lift: number } {
  const p = motion ? progress : 0.5;
  const sweep = kind === "wide" ? 0.14 : 0.06;
  return { azimuth: (p - 0.5) * sweep, lift: (0.5 - p) * 0.04 };
}

/** Height in px that frames the whole layout, through the whole orbit, in a card this wide. */
export function cardHeight(widthPx: number, layout: Layout): number {
  const { minX, maxX, minZ, maxZ } = layout.bounds;
  const el = elevation(layout.kind);
  const swing = Math.abs(orbit(0, true, layout.kind).azimuth);
  const spanX = maxX - minX;
  const spanZ = maxZ - minZ;
  const projW = spanX * Math.cos(swing) + spanZ * Math.sin(swing);
  const projH = spanZ * Math.sin(el) + (HEADROOM + TILE.h) * Math.cos(el);
  return Math.max(
    380,
    Math.round(((widthPx * (projH / 0.96)) / (projW / 0.97)) * 1.01),
  );
}

/** Space the card keeps from the edges of the ground opened for it, px. */
export const CARD_INSET = 6;

/**
 * Depth (world units) to open under a tile's row in the bands for a card this tall (px), given how wide an
 * illustration shows on screen (px): the card then sits on open ground and covers no tile, name or caption.
 */
export function openDepth(
  cardPx: number,
  iconPx: number,
  kind: LayoutKind,
): number {
  const perUnit = (iconPx / ICON) * Math.sin(elevation(kind));
  return (cardPx + CARD_INSET * 2) / Math.max(1e-6, perUnit);
}

/** Pixel size to draw an illustration's texture at, so it is never magnified on screen (crisp at every width). */
export function iconTextureSize(iconPx: number, pixelRatio: number): number {
  const need = Math.max(32, iconPx * Math.max(1, pixelRatio));
  return Math.min(1024, Math.ceil(need / 32) * 32);
}
