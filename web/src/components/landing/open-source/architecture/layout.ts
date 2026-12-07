// Layout and flow maths of the architecture map: no three.js here, so it is cheap to test and to read.
// x runs along the flow (left to right), z toward the viewer, y up; one unit is about 40 px on the wide map.
import { GROUPS, LINKS, NODES, type ArchLink, type GroupId } from "./services";

export type Vec3 = readonly [number, number, number];

export const BLOCK = { w: 2.5, h: 0.8, d: 1.3 } as const;
export const PLATE_PAD = 0.55;
/** Extra strip along the back edge of a plate that carries the group name. */
export const PLATE_LABEL = 1.4;
export const PLATE_H = 0.12;
const COL_GAP = 4.1;
const ROW_GAP = 1.9;
const BAND_COL_GAP = BLOCK.w + 0.55;
const BAND_GAP = 0.9;
export const LIFT_ON_HOVER = 0.38;
/** Height above the back edge of the stage that the view keeps clear. */
export const HEADROOM = 1.1;

export type LayoutKind = "wide" | "bands";

export interface LayoutOptions {
  kind: LayoutKind;
  /** Blocks per row inside a band (bands only). */
  columns?: number;
}

export interface Placed {
  id: string;
  x: number;
  z: number;
}

export interface Plate {
  id: GroupId;
  x: number;
  z: number;
  w: number;
  d: number;
}

export interface Layout {
  kind: LayoutKind;
  nodes: Record<string, Placed>;
  plates: Plate[];
  bounds: { minX: number; maxX: number; minZ: number; maxZ: number };
}

function plateOf(group: GroupId, members: Placed[]): Plate {
  const xs = members.map((m) => m.x);
  const zs = members.map((m) => m.z);
  const minX = Math.min(...xs) - BLOCK.w / 2 - PLATE_PAD;
  const maxX = Math.max(...xs) + BLOCK.w / 2 + PLATE_PAD;
  const minZ = Math.min(...zs) - BLOCK.d / 2 - PLATE_PAD - PLATE_LABEL;
  const maxZ = Math.max(...zs) + BLOCK.d / 2 + PLATE_PAD;
  return {
    id: group,
    x: (minX + maxX) / 2,
    z: (minZ + maxZ) / 2,
    w: maxX - minX,
    d: maxZ - minZ,
  };
}

function finish(
  kind: LayoutKind,
  nodes: Record<string, Placed>,
  groupNodes: Map<GroupId, Placed[]>,
): Layout {
  const plates = GROUPS.map((g) => plateOf(g.id, groupNodes.get(g.id) ?? []));
  const bounds = {
    minX: Math.min(...plates.map((p) => p.x - p.w / 2)),
    maxX: Math.max(...plates.map((p) => p.x + p.w / 2)),
    minZ: Math.min(...plates.map((p) => p.z - p.d / 2)),
    maxZ: Math.max(...plates.map((p) => p.z + p.d / 2)),
  };
  const cx = (bounds.minX + bounds.maxX) / 2;
  const cz = (bounds.minZ + bounds.maxZ) / 2;
  const shift = <T extends { x: number; z: number }>(item: T): T => ({
    ...item,
    x: item.x - cx,
    z: item.z - cz,
  });
  const shifted: Record<string, Placed> = {};
  for (const [id, p] of Object.entries(nodes)) shifted[id] = shift(p);
  return {
    kind,
    nodes: shifted,
    plates: plates.map(shift),
    bounds: {
      minX: bounds.minX - cx,
      maxX: bounds.maxX - cx,
      minZ: bounds.minZ - cz,
      maxZ: bounds.maxZ - cz,
    },
  };
}

/** Wide: one column per group, flow left to right. Bands: one band per group, stacked top to bottom. */
export function layoutNodes(options: LayoutOptions): Layout {
  const nodes: Record<string, Placed> = {};
  const groupNodes = new Map<GroupId, Placed[]>();
  const push = (group: GroupId, placed: Placed) => {
    nodes[placed.id] = placed;
    groupNodes.set(group, [...(groupNodes.get(group) ?? []), placed]);
  };

  if (options.kind === "wide") {
    for (const node of NODES) {
      const column = GROUPS.find((g) => g.id === node.group)!.column;
      push(node.group, {
        id: node.id,
        x: column * COL_GAP,
        z: node.row * ROW_GAP,
      });
    }
    return finish("wide", nodes, groupNodes);
  }

  const columns = Math.max(1, options.columns ?? 2);
  let cursor = 0;
  for (const group of GROUPS) {
    const members = NODES.filter((n) => n.group === group.id).sort(
      (a, b) => a.row - b.row,
    );
    const rows = Math.ceil(members.length / columns);
    members.forEach((node, index) => {
      const row = Math.floor(index / columns);
      const inRow = Math.min(columns, members.length - row * columns);
      const col = index % columns;
      push(group.id, {
        id: node.id,
        x: (col - (inRow - 1) / 2) * BAND_COL_GAP,
        z: cursor + row * ROW_GAP,
      });
    });
    cursor +=
      (rows - 1) * ROW_GAP + BLOCK.d + PLATE_PAD * 2 + PLATE_LABEL + BAND_GAP;
  }
  return finish("bands", nodes, groupNodes);
}

/** Blocks per band row for a container this wide (px); null selects the wide layout. */
export function layoutFor(widthPx: number, viewportPx: number): LayoutOptions {
  if (viewportPx >= 1024 && widthPx >= 900) return { kind: "wide" };
  return { kind: "bands", columns: widthPx >= 600 ? 4 : 2 };
}

/** Distance along a ray from the centre of a box (half sizes hx, hz) to its edge, as a fraction of the ray to `to`. */
export function boxExit(
  from: { x: number; z: number },
  to: { x: number; z: number },
  hx: number,
  hz: number,
): number {
  const dx = Math.abs(to.x - from.x);
  const dz = Math.abs(to.z - from.z);
  if (dx === 0 && dz === 0) return 0;
  const tx = dx === 0 ? Infinity : hx / dx;
  const tz = dz === 0 ? Infinity : hz / dz;
  return Math.min(tx, tz, 1);
}

/** The four control points of a link: it leaves one block's edge, arcs over whatever lies between and lands on the other's edge. */
export function linkControls(
  a: { x: number; z: number },
  b: { x: number; z: number },
): [Vec3, Vec3, Vec3, Vec3] {
  const hx = BLOCK.w / 2 + 0.06;
  const hz = BLOCK.d / 2 + 0.06;
  const ta = boxExit(a, b, hx, hz);
  const tb = boxExit(b, a, hx, hz);
  const y = BLOCK.h * 0.55 + PLATE_H;
  const p0: Vec3 = [a.x + (b.x - a.x) * ta, y, a.z + (b.z - a.z) * ta];
  const p3: Vec3 = [b.x + (a.x - b.x) * tb, y, b.z + (a.z - b.z) * tb];
  const span = Math.hypot(p3[0] - p0[0], p3[2] - p0[2]);
  const lift = Math.min(2.4, 0.12 * span + 0.1);
  const mix = (t: number): Vec3 => [
    p0[0] + (p3[0] - p0[0]) * t,
    y + lift,
    p0[2] + (p3[2] - p0[2]) * t,
  ];
  return [p0, mix(0.3), mix(0.7), p3];
}

export function bezierPoint(c: readonly Vec3[], t: number): Vec3 {
  const u = 1 - t;
  const w = [u * u * u, 3 * u * u * t, 3 * u * t * t, t * t * t];
  return [0, 1, 2].map((i) =>
    c.reduce((sum, p, k) => sum + p[i] * w[k], 0),
  ) as unknown as Vec3;
}

export function curveLength(c: readonly Vec3[], steps = 48): number {
  let length = 0;
  let prev = bezierPoint(c, 0);
  for (let i = 1; i <= steps; i++) {
    const next = bezierPoint(c, i / steps);
    length += Math.hypot(
      next[0] - prev[0],
      next[1] - prev[1],
      next[2] - prev[2],
    );
    prev = next;
  }
  return length;
}

export interface PlacedLink {
  link: ArchLink;
  controls: [Vec3, Vec3, Vec3, Vec3];
  length: number;
}

export function placeLinks(layout: Layout): PlacedLink[] {
  return LINKS.map((link) => {
    const controls = linkControls(
      layout.nodes[link.from],
      layout.nodes[link.to],
    );
    return { link, controls, length: curveLength(controls) };
  });
}

/** Spacing of the light pulses along a link, in world units, and the phase gained per full scroll through the card. */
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
  const sweep = kind === "wide" ? 0.26 : 0.1;
  return { azimuth: (p - 0.5) * sweep, lift: (0.5 - p) * 0.06 };
}

/** Camera elevation by layout: the bands read best from higher up. */
export function elevation(kind: LayoutKind): number {
  return kind === "wide" ? 0.62 : 0.72;
}

/** Height in px that frames the whole layout, through the whole orbit, in a card this wide. */
export function cardHeight(
  widthPx: number,
  layout: Layout,
  kind: LayoutKind,
): number {
  const { minX, maxX, minZ, maxZ } = layout.bounds;
  const el = elevation(kind);
  const swing = Math.abs(orbit(0, true, kind).azimuth);
  const spanX = maxX - minX;
  const spanZ = maxZ - minZ;
  const projW = spanX * Math.cos(swing) + spanZ * Math.sin(swing);
  const projH = spanZ * Math.sin(el) + HEADROOM * Math.cos(el);
  return Math.max(
    380,
    Math.round(((widthPx * (projH / 0.94)) / (projW / 0.96)) * 1.02),
  );
}
