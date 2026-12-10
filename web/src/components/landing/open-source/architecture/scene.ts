// The architecture map in three.js, drawn the way engineering teams draw architecture: every component is a tile with
// its Apparule illustration, zones are boundaries on the ground (a dashed Cloud, boxes for clients and providers) and
// links are arrows with arrowheads carrying moving light. Loaded only when the card nears the viewport. Labels are
// HTML, so this module draws no text. Every colour is a landing token, drawn unlit so it stays the token's own.
import {
  BufferAttribute,
  BufferGeometry,
  CanvasTexture,
  Color,
  DoubleSide,
  ExtrudeGeometry,
  Group,
  LinearFilter,
  Mesh,
  MeshBasicMaterial,
  NoToneMapping,
  OrthographicCamera,
  PlaneGeometry,
  Raycaster,
  Scene,
  ShaderMaterial,
  Shape,
  ShapeUtils,
  SRGBColorSpace,
  Vector2,
  Vector3,
  WebGLRenderer,
  type Material,
} from "three";
import {
  FLOW,
  HEADROOM,
  ICON,
  LIFT_ON_HOVER,
  PLATE_LABEL,
  TILE,
  elevation,
  flowPhase,
  iconTextureSize,
  orbit,
  routeLinks,
  type Layout,
  type Point,
  type Rect,
  type Route,
} from "./layout";
import {
  NODES,
  iconSrc,
  type ArchNode,
  type GroupId,
  type IconKind,
  type LinkKind,
  type ZoneId,
} from "./services";

export interface MapTheme {
  dark: boolean;
  ground: Color;
  raised: Color;
  surface: Color;
  line: Color;
  lineStrong: Color;
  text: Color;
  accent: Color;
  fits: Color;
}

/** Reads the landing tokens of the scope the card sits in. */
export function readMapTheme(scope: Element): MapTheme {
  const style = getComputedStyle(scope);
  const read = (name: string, fallback: string) =>
    new Color(style.getPropertyValue(name).trim() || fallback);
  const ground = read("--ln-ground", "#eef1f6");
  return {
    dark: ground.r + ground.g + ground.b < 1.2,
    ground,
    raised: read("--ln-raised", "#f5f7fa"),
    surface: read("--ln-surface", "#ffffff"),
    line: read("--ln-line", "#dde2eb"),
    lineStrong: read("--ln-line-strong", "#b9c2d2"),
    text: read("--ln-text", "#1e2433"),
    accent: read("--ln-accent", "#6d5be8"),
    fits: read("--ln-fits", "#1f7a4d"),
  };
}

export interface ScreenPoint {
  id: string;
  /** Centre of the tile, px. */
  x: number;
  /** Front edge of the tile's top, where its name hangs, px. */
  y: number;
  /** Back edge of the tile's top, px. */
  top: number;
  /** Width of the tile on screen, px. */
  w: number;
}

export interface Projection {
  nodes: ScreenPoint[];
  groups: { id: GroupId; x: number; y: number }[];
  zones: { id: ZoneId; x: number; y: number }[];
  /** Width of an illustration on screen, px. */
  icon: number;
  /** The ground opened for a card in the bands, on screen, px. */
  open: { left: number; right: number; top: number; bottom: number } | null;
  /** Width of a band (a group's plate) on screen, px. */
  band: number;
}

export interface MapScene {
  resize(width: number, height: number): void;
  setLayout(layout: Layout): void;
  setTheme(theme: MapTheme): void;
  setHover(id: string | null): void;
  setMotion(on: boolean): void;
  setProgress(progress: number): void;
  /** Advances animation by `dt` seconds and draws. Returns true while something is still moving. */
  frame(seconds: number, dt: number): boolean;
  pick(x: number, y: number): string | null;
  project(): Projection;
  /** Pixel size the illustrations are drawn at (for tests: never below their size on screen). */
  iconTexturePx(): number;
  dispose(): void;
}

const KIND_COLOR: Record<LinkKind, "accent" | "text" | "fits"> = {
  request: "accent",
  event: "text",
  data: "fits",
};

const LINK_VERTEX = /* glsl */ `
  varying vec2 vUv;
  void main() {
    vUv = uv;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

// A comet runs along the arrow: sharp head, tail behind it, repeated every `uSpacing` units; both-way links carry a
// second train the other way.
const LINK_FRAGMENT = /* glsl */ `
  uniform vec3 uColor;
  uniform vec3 uGlow;
  uniform float uBaseAlpha;
  uniform float uLen;
  uniform float uSpacing;
  uniform float uPhase;
  uniform float uBoth;
  uniform float uMotion;
  uniform float uFade;
  varying vec2 vUv;
  float comet(float d) {
    return pow(1.0 - d, 3.0) * smoothstep(1.0, 0.93, d);
  }
  void main() {
    float along = vUv.x * uLen / uSpacing;
    float fwd = comet(fract(uPhase - along));
    float back = uBoth > 0.5 ? comet(fract(uPhase + along + 0.5)) : 0.0;
    float pulse = clamp(fwd + back, 0.0, 1.0) * uMotion;
    vec3 rgb = mix(uColor, uGlow, pulse * 0.55);
    float alpha = mix(uBaseAlpha, 1.0, pulse) * uFade;
    gl_FragColor = vec4(rgb, alpha);
    #include <colorspace_fragment>
  }
`;

const LINK_W = 0.085;
const HEAD_L = 0.42;
const HEAD_W = 0.34;
const OUTLINE_W = 0.045;
const CORNER = 0.45;

/** Ground layers, back to front; tiles draw over all of them. */
const LAYER = {
  zoneFill: 0,
  plate: 1,
  outline: 2,
  shadow: 3,
  link: 4,
  head: 5,
  tile: 10,
  icon: 11,
  /** The heads into a lifted tile: drawn over it, so a raised tile never hides which way its arrows point. */
  headOver: 12,
} as const;
const Y = { zoneFill: 0.001, plate: 0.002, outline: 0.003, link: 0.004 };

// Shapes are built in screen-like space (x, z·k), where k is the camera's foreshortening, so corners look round and
// lines keep one width on screen whichever way they run; `lift` turns them back into the ground plane.
type Flat = [number, number];

function roundedRect(r: Rect, k: number, radius: number): Flat[] {
  const x0 = r.minX;
  const x1 = r.maxX;
  const y0 = r.minZ * k;
  const y1 = r.maxZ * k;
  const rad = Math.min(radius, (x1 - x0) / 2, (y1 - y0) / 2);
  const pts: Flat[] = [];
  const arc = (cx: number, cy: number, a0: number) => {
    for (let i = 0; i <= 8; i++) {
      const a = a0 + (i / 8) * (Math.PI / 2);
      pts.push([cx + Math.cos(a) * rad, cy + Math.sin(a) * rad]);
    }
  };
  arc(x1 - rad, y0 + rad, -Math.PI / 2);
  arc(x1 - rad, y1 - rad, 0);
  arc(x0 + rad, y1 - rad, Math.PI / 2);
  arc(x0 + rad, y0 + rad, Math.PI);
  return pts;
}

/** Rounds the corners of an orthogonal polyline (already in flat space). */
function roundCorners(points: Flat[], radius: number): Flat[] {
  if (points.length < 3) return points;
  const out: Flat[] = [points[0]];
  for (let i = 1; i < points.length - 1; i++) {
    const [ax, ay] = points[i - 1];
    const [bx, by] = points[i];
    const [cx, cy] = points[i + 1];
    const l1 = Math.hypot(bx - ax, by - ay);
    const l2 = Math.hypot(cx - bx, cy - by);
    const r = Math.min(radius, l1 / 2, l2 / 2);
    const u1: Flat = [(bx - ax) / l1, (by - ay) / l1];
    const u2: Flat = [(cx - bx) / l2, (cy - by) / l2];
    const p: Flat = [bx - u1[0] * r, by - u1[1] * r];
    const q: Flat = [bx + u2[0] * r, by + u2[1] * r];
    for (let s = 0; s <= 6; s++) {
      const t = s / 6;
      // A quadratic curve through the corner: close to a quarter circle, and smooth.
      const x = (1 - t) * (1 - t) * p[0] + 2 * (1 - t) * t * bx + t * t * q[0];
      const y = (1 - t) * (1 - t) * p[1] + 2 * (1 - t) * t * by + t * t * q[1];
      out.push([x, y]);
    }
  }
  out.push(points[points.length - 1]);
  return out;
}

function pathLength(points: Flat[]): number {
  let length = 0;
  for (let i = 1; i < points.length; i++)
    length += Math.hypot(
      points[i][0] - points[i - 1][0],
      points[i][1] - points[i - 1][1],
    );
  return length;
}

/** A flat strip of one width along a path, with uv.x running 0 to 1 along it. */
function ribbon(
  paths: Flat[][],
  halfWidth: number,
  y: number,
  k: number,
  closed = false,
): BufferGeometry {
  const pos: number[] = [];
  const uv: number[] = [];
  const index: number[] = [];
  for (const raw of paths) {
    const path = closed ? [...raw, raw[0]] : raw;
    if (path.length < 2) continue;
    const total = pathLength(path) || 1;
    const base = pos.length / 3;
    let run = 0;
    for (let i = 0; i < path.length; i++) {
      if (i > 0)
        run += Math.hypot(
          path[i][0] - path[i - 1][0],
          path[i][1] - path[i - 1][1],
        );
      const prev = path[Math.max(0, i - 1)];
      const next = path[Math.min(path.length - 1, i + 1)];
      let dx = next[0] - prev[0];
      let dy = next[1] - prev[1];
      const len = Math.hypot(dx, dy) || 1;
      dx /= len;
      dy /= len;
      const nx = -dy * halfWidth;
      const ny = dx * halfWidth;
      pos.push(path[i][0] + nx, y, (path[i][1] + ny) / k);
      pos.push(path[i][0] - nx, y, (path[i][1] - ny) / k);
      uv.push(run / total, 0, run / total, 1);
      if (i > 0) {
        const a = base + (i - 1) * 2;
        index.push(a, a + 1, a + 2, a + 1, a + 3, a + 2);
      }
    }
  }
  const g = new BufferGeometry();
  g.setAttribute("position", new BufferAttribute(new Float32Array(pos), 3));
  g.setAttribute("uv", new BufferAttribute(new Float32Array(uv), 2));
  g.setIndex(index);
  return g;
}

/** Cuts a closed path into dashes. */
function dashes(path: Flat[], dash: number, gap: number): Flat[][] {
  const loop = [...path, path[0]];
  const out: Flat[][] = [];
  let current: Flat[] = [];
  let on = true;
  let left = dash;
  for (let i = 1; i < loop.length; i++) {
    let [ax, ay] = loop[i - 1];
    const [bx, by] = loop[i];
    let seg = Math.hypot(bx - ax, by - ay);
    if (on && current.length === 0) current.push([ax, ay]);
    while (seg > 1e-9) {
      const step = Math.min(seg, left);
      const t = step / seg;
      const nx = ax + (bx - ax) * t;
      const ny = ay + (by - ay) * t;
      if (on) current.push([nx, ny]);
      seg -= step;
      left -= step;
      ax = nx;
      ay = ny;
      if (left <= 1e-9) {
        if (on && current.length > 1) out.push(current);
        current = [];
        on = !on;
        left = on ? dash : gap;
        if (on) current.push([ax, ay]);
      }
    }
  }
  if (on && current.length > 1) out.push(current);
  return out;
}

/** A filled flat polygon on the ground. */
function fill(path: Flat[], y: number, k: number): BufferGeometry {
  const contour = path.map(([x, z]) => new Vector2(x, z));
  const faces = ShapeUtils.triangulateShape(contour, []);
  const pos: number[] = [];
  for (const [x, z] of path) pos.push(x, y, z / k);
  const g = new BufferGeometry();
  g.setAttribute("position", new BufferAttribute(new Float32Array(pos), 3));
  g.setIndex(faces.flat());
  return g;
}

/** Arrowhead triangles at the ends of a route that point into a tile. */
function heads(
  path: Flat[],
  atEnd: boolean,
  atStart: boolean,
  y: number,
  k: number,
) {
  const pos: number[] = [];
  const add = (tip: Flat, from: Flat) => {
    const dx = tip[0] - from[0];
    const dy = tip[1] - from[1];
    const len = Math.hypot(dx, dy) || 1;
    const ux = dx / len;
    const uy = dy / len;
    const bx = tip[0] - ux * HEAD_L;
    const by = tip[1] - uy * HEAD_L;
    const w = HEAD_W / 2;
    pos.push(tip[0], y, tip[1] / k);
    pos.push(bx - uy * w, y, (by + ux * w) / k);
    pos.push(bx + uy * w, y, (by - ux * w) / k);
  };
  if (atEnd) add(path[path.length - 1], path[path.length - 2]);
  if (atStart) add(path[0], path[1]);
  const g = new BufferGeometry();
  g.setAttribute("position", new BufferAttribute(new Float32Array(pos), 3));
  return g;
}

/** Shortens a path at its ends, so the strip stops where an arrowhead begins. */
function trim(path: Flat[], start: number, end: number): Flat[] {
  const out = path.map((p) => [...p] as Flat);
  const cut = (from: number, dir: 1 | -1, amount: number) => {
    const a = out[from];
    const b = out[from + dir];
    const len = Math.hypot(b[0] - a[0], b[1] - a[1]);
    const t = Math.min(0.9, amount / (len || 1));
    out[from] = [a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t];
  };
  if (start > 0) cut(0, 1, start);
  if (end > 0) cut(out.length - 1, -1, end);
  return out;
}

function softDisc(): CanvasTexture {
  const size = 128;
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext("2d")!;
  const g = ctx.createRadialGradient(
    size / 2,
    size / 2,
    0,
    size / 2,
    size / 2,
    size / 2,
  );
  g.addColorStop(0, "rgba(255,255,255,1)");
  g.addColorStop(0.5, "rgba(255,255,255,0.5)");
  g.addColorStop(1, "rgba(255,255,255,0)");
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, size, size);
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  return texture;
}

interface TileRef {
  node: ArchNode;
  group: Group;
  body: Mesh;
  icon: Mesh;
  shadow: Mesh;
  lift: number;
  liftTarget: number;
}

interface LinkRef {
  route: Route;
  strip: Mesh;
  head: Mesh;
  material: ShaderMaterial;
  headMaterial: MeshBasicMaterial;
}

interface IconArt {
  image: HTMLImageElement | null;
  canvas: HTMLCanvasElement;
  texture: CanvasTexture;
}

function loadImage(src: string): Promise<HTMLImageElement> {
  return new Promise((resolve, reject) => {
    const image = new Image();
    image.decoding = "async";
    image.onload = () => resolve(image);
    image.onerror = () => reject(new Error(`Could not load ${src}`));
    image.src = src;
  });
}

export function createMapScene(
  canvas: HTMLCanvasElement,
  options: { lite: boolean; motion: boolean; onChange?: () => void },
): MapScene {
  const renderer = new WebGLRenderer({
    canvas,
    antialias: true,
    alpha: false,
    powerPreference: options.lite ? "low-power" : "high-performance",
  });
  renderer.outputColorSpace = SRGBColorSpace;
  renderer.toneMapping = NoToneMapping;

  const scene = new Scene();
  const camera = new OrthographicCamera(-1, 1, 1, -1, 1, 600);
  const disc = softDisc();
  const root = new Group();
  scene.add(root);

  let motion = options.motion;
  let theme: MapTheme | null = null;
  let layout: Layout | null = null;
  let tiles: TileRef[] = [];
  let links: LinkRef[] = [];
  let groundMeshes: { mesh: Mesh; role: "zone" | "plate" | "outline" }[] = [];
  let built: { dispose(): void }[] = [];
  let width = 1;
  let height = 1;
  let progress = 0.5;
  let hover: string | null = null;
  let texturePx = 0;
  let iconTheme: "light" | "dark" | null = null;
  let iconLoad = 0;
  const art = new Map<IconKind, IconArt>();
  const raycaster = new Raycaster();
  const ndc = new Vector2();

  const track = <T extends { dispose(): void }>(item: T): T => {
    built.push(item);
    return item;
  };

  const clearRoot = () => {
    root.clear();
    built.forEach((d) => d.dispose());
    built = [];
    tiles = [];
    links = [];
    groundMeshes = [];
  };

  function iconArt(kind: IconKind): IconArt {
    let entry = art.get(kind);
    if (!entry) {
      const c = document.createElement("canvas");
      c.width = c.height = 2;
      const texture = new CanvasTexture(c);
      texture.colorSpace = SRGBColorSpace;
      texture.minFilter = LinearFilter;
      texture.magFilter = LinearFilter;
      texture.generateMipmaps = false;
      entry = { image: null, canvas: c, texture };
      art.set(kind, entry);
    }
    return entry;
  }

  // Draws each illustration at the size it takes on screen (times the pixel ratio), so it is never magnified.
  function paintIcons() {
    if (!texturePx) return;
    for (const entry of art.values()) {
      if (!entry.image) continue;
      if (entry.canvas.width !== texturePx) {
        entry.canvas = document.createElement("canvas");
        entry.canvas.width = entry.canvas.height = texturePx;
        const old = entry.texture;
        entry.texture = new CanvasTexture(entry.canvas);
        entry.texture.colorSpace = SRGBColorSpace;
        entry.texture.minFilter = LinearFilter;
        entry.texture.magFilter = LinearFilter;
        entry.texture.generateMipmaps = false;
        entry.texture.anisotropy = renderer.capabilities.getMaxAnisotropy();
        old.dispose();
      }
      const ctx = entry.canvas.getContext("2d")!;
      ctx.clearRect(0, 0, texturePx, texturePx);
      ctx.drawImage(entry.image, 0, 0, texturePx, texturePx);
      entry.texture.needsUpdate = true;
    }
    for (const tile of tiles) {
      const material = tile.icon.material as MeshBasicMaterial;
      const entry = art.get(tile.node.icon);
      if (entry && material.map !== entry.texture) {
        material.map = entry.texture;
        material.needsUpdate = true;
      }
      material.visible = !!entry?.image;
    }
  }

  function loadIcons(dark: boolean) {
    const next = dark ? "dark" : "light";
    if (iconTheme === next) return;
    iconTheme = next;
    const load = ++iconLoad;
    const kinds = [...new Set(NODES.map((n) => n.icon))];
    void Promise.all(
      kinds.map((kind) =>
        loadImage(iconSrc(kind, dark)).then((image) => ({ kind, image })),
      ),
    )
      .then((images) => {
        if (load !== iconLoad) return;
        for (const { kind, image } of images) iconArt(kind).image = image;
        paintIcons();
        options.onChange?.();
      })
      .catch(() => {
        // A missing picture leaves its tile plain; the name and card still say what it is.
      });
  }

  function build() {
    if (!layout || !theme) return;
    clearRoot();
    const k = Math.sin(elevation(layout.kind));

    for (const zone of layout.zones) {
      const path = roundedRect(zone, k, 0.55);
      if (!zone.dashed) {
        const mesh = new Mesh(
          track(fill(path, Y.zoneFill, k)),
          track(
            new MeshBasicMaterial({
              transparent: true,
              depthWrite: false,
              side: DoubleSide,
            }),
          ),
        );
        mesh.renderOrder = LAYER.zoneFill;
        root.add(mesh);
        groundMeshes.push({ mesh, role: "zone" });
      }
      const outline = new Mesh(
        track(
          zone.dashed
            ? ribbon(dashes(path, 0.32, 0.22), OUTLINE_W, Y.outline, k)
            : ribbon([path], OUTLINE_W * 0.8, Y.outline, k, true),
        ),
        track(
          new MeshBasicMaterial({
            transparent: true,
            depthWrite: false,
            side: DoubleSide,
          }),
        ),
      );
      outline.renderOrder = LAYER.outline;
      root.add(outline);
      groundMeshes.push({ mesh: outline, role: "outline" });
    }
    for (const plate of layout.plates) {
      if (!plate.drawn) continue;
      const mesh = new Mesh(
        track(fill(roundedRect(plate, k, 0.45), Y.plate, k)),
        track(
          new MeshBasicMaterial({
            transparent: true,
            depthWrite: false,
            side: DoubleSide,
          }),
        ),
      );
      mesh.renderOrder = LAYER.plate;
      root.add(mesh);
      groundMeshes.push({ mesh, role: "plate" });
    }

    // Tiles: a rounded slab, its top drawn in screen-like space so the corners read round; the illustration lies on
    // top, stretched along the depth by 1/k so the camera shows it upright and at its own proportions.
    const d = layout.tileD;
    const shape = new Shape();
    {
      const pts = roundedRect(
        { minX: -TILE.w / 2, maxX: TILE.w / 2, minZ: -d / 2, maxZ: d / 2 },
        k,
        TILE.radius,
      );
      shape.moveTo(pts[0][0], pts[0][1]);
      for (const p of pts.slice(1)) shape.lineTo(p[0], p[1]);
      shape.closePath();
    }
    const slab = track(
      new ExtrudeGeometry(shape, {
        depth: TILE.h,
        bevelEnabled: false,
        curveSegments: 4,
      }),
    );
    {
      const p = slab.getAttribute("position");
      for (let i = 0; i < p.count; i++) {
        const x = p.getX(i);
        const fy = p.getY(i);
        const e = p.getZ(i);
        p.setXYZ(i, x, e, fy / k);
      }
      p.needsUpdate = true;
      slab.computeBoundingBox();
      slab.computeBoundingSphere();
    }
    const iconGeometry = track(new PlaneGeometry(ICON, ICON / k));
    iconGeometry.rotateX(-Math.PI / 2);
    const shadowGeometry = track(new PlaneGeometry(TILE.w * 1.35, d * 1.25));
    shadowGeometry.rotateX(-Math.PI / 2);

    for (const node of NODES) {
      const spot = layout.nodes[node.id];
      const group = new Group();
      group.position.set(spot.x, 0, spot.z);
      const capMaterial = track(new MeshBasicMaterial({ side: DoubleSide }));
      const sideMaterial = track(new MeshBasicMaterial({ side: DoubleSide }));
      const body = new Mesh(slab, [capMaterial, sideMaterial] as Material[]);
      body.renderOrder = LAYER.tile;
      body.userData.id = node.id;
      const entry = iconArt(node.icon);
      const icon = new Mesh(
        iconGeometry,
        track(
          new MeshBasicMaterial({
            map: entry.texture,
            transparent: true,
            depthWrite: false,
            polygonOffset: true,
            polygonOffsetFactor: -2,
            polygonOffsetUnits: -2,
            visible: !!entry.image,
          }),
        ),
      );
      icon.position.set(0, TILE.h + 0.004, 0);
      icon.renderOrder = LAYER.icon;
      group.add(body, icon);
      const shadow = new Mesh(
        shadowGeometry,
        track(
          new MeshBasicMaterial({
            map: disc,
            color: 0x000000,
            transparent: true,
            depthWrite: false,
          }),
        ),
      );
      shadow.position.set(spot.x, 0.0045, spot.z + 0.12);
      shadow.renderOrder = LAYER.shadow;
      root.add(shadow, group);
      tiles.push({ node, group, body, icon, shadow, lift: 0, liftTarget: 0 });
    }

    for (const route of routeLinks(layout)) {
      const flat: Flat[] = route.points.map(([x, z]: Point) => [x, z * k]);
      const both = route.link.both === true;
      const rounded = roundCorners(flat, CORNER);
      const strip = trim(rounded, both ? HEAD_L * 0.8 : 0, HEAD_L * 0.8);
      const material = track(
        new ShaderMaterial({
          vertexShader: LINK_VERTEX,
          fragmentShader: LINK_FRAGMENT,
          transparent: true,
          depthWrite: false,
          side: DoubleSide,
          uniforms: {
            uColor: { value: new Color() },
            uGlow: { value: new Color() },
            uBaseAlpha: { value: 0.7 },
            uLen: { value: pathLength(strip) },
            uSpacing: { value: FLOW.spacing },
            uPhase: { value: 0 },
            uBoth: { value: both ? 1 : 0 },
            uMotion: { value: 1 },
            uFade: { value: 1 },
          },
        }),
      );
      const mesh = new Mesh(
        track(ribbon([strip], LINK_W / 2, Y.link, k)),
        material,
      );
      mesh.renderOrder = LAYER.link;
      const headMaterial = track(
        new MeshBasicMaterial({
          transparent: true,
          depthWrite: false,
          side: DoubleSide,
        }),
      );
      const head = new Mesh(
        track(heads(rounded, true, both, Y.link, k)),
        headMaterial,
      );
      head.renderOrder = LAYER.head;
      root.add(mesh, head);
      links.push({ route, strip: mesh, head, material, headMaterial });
    }
    applyTheme();
    applyHover();
    fit();
    paintIcons();
  }

  function applyTheme() {
    if (!theme) return;
    renderer.setClearColor(theme.raised, 1);
    // Plates sit a step below the card, tiles a step above them.
    const plate = theme.dark ? theme.surface : theme.ground;
    const tile = theme.dark ? theme.raised : theme.surface;
    const tileSide = theme.dark ? theme.ground : theme.line;
    for (const { mesh, role } of groundMeshes) {
      const material = mesh.material as MeshBasicMaterial;
      if (role === "outline") material.color.copy(theme.lineStrong);
      else material.color.copy(plate);
      material.opacity = 1;
    }
    for (const t of tiles) {
      const [cap, side] = t.body.material as MeshBasicMaterial[];
      cap.color.copy(tile);
      side.color.copy(tileSide);
      (t.shadow.material as MeshBasicMaterial).opacity = theme.dark
        ? 0.35
        : 0.1;
    }
    for (const { route, material, headMaterial } of links) {
      const color = theme[KIND_COLOR[route.link.kind]];
      material.uniforms.uColor.value.copy(color);
      material.uniforms.uGlow.value.copy(
        theme.dark ? theme.text : theme.surface,
      );
      headMaterial.color.copy(color);
    }
    loadIcons(theme.dark);
  }

  function applyHover() {
    for (const t of tiles)
      t.liftTarget = t.node.id === hover ? LIFT_ON_HOVER : 0;
    // The arrows of the tile in focus stay lit; the rest recede.
    for (const { route, head, material, headMaterial } of links) {
      const related =
        hover === null || route.link.from === hover || route.link.to === hover;
      material.uniforms.uFade.value = related ? 1 : 0.22;
      headMaterial.opacity = related ? 1 : 0.22;
      // a head pointing into the raised tile is drawn over it
      const into =
        hover !== null &&
        (route.link.to === hover ||
          (route.link.both === true && route.link.from === hover));
      head.renderOrder = into ? LAYER.headOver : LAYER.head;
      headMaterial.depthTest = !into;
    }
  }

  // The zones, with a little headroom along the back edge for a lifted tile.
  const corners = (): Vector3[] => {
    if (!layout) return [];
    const { minX, maxX, minZ, maxZ } = layout.bounds;
    return [
      new Vector3(minX, 0, maxZ),
      new Vector3(maxX, 0, maxZ),
      new Vector3(minX, HEADROOM + TILE.h, minZ),
      new Vector3(maxX, HEADROOM + TILE.h, minZ),
    ];
  };

  const DISTANCE = 160;
  function place(azimuth: number, liftY: number) {
    const el = elevation(layout?.kind ?? "wide");
    camera.position.set(
      Math.sin(azimuth) * Math.cos(el) * DISTANCE,
      Math.sin(el) * DISTANCE + liftY,
      Math.cos(azimuth) * Math.cos(el) * DISTANCE,
    );
    camera.lookAt(0, 0, 0);
    camera.updateMatrixWorld();
  }

  // The smallest view that holds the whole layout through the whole orbit, centred.
  function fit() {
    if (!layout) return;
    const aspect = width / height;
    const swing = Math.abs(orbit(0, true, layout.kind).azimuth);
    let half = 0;
    let cx = 0;
    let cy = 0;
    for (const az of [-swing, 0, swing]) {
      place(az, 0);
      let minX = Infinity;
      let maxX = -Infinity;
      let minY = Infinity;
      let maxY = -Infinity;
      for (const p of corners()) {
        const v = p.clone().applyMatrix4(camera.matrixWorldInverse);
        minX = Math.min(minX, v.x);
        maxX = Math.max(maxX, v.x);
        minY = Math.min(minY, v.y);
        maxY = Math.max(maxY, v.y);
      }
      half = Math.max(
        half,
        (maxY - minY) / 2 / 0.96,
        (maxX - minX) / 2 / aspect / 0.97,
      );
      if (az === 0) {
        cx = (minX + maxX) / 2;
        cy = (minY + maxY) / 2;
      }
    }
    camera.left = cx - half * aspect;
    camera.right = cx + half * aspect;
    camera.top = cy + half;
    camera.bottom = cy - half;
    camera.updateProjectionMatrix();
    // Pixels per world unit across the screen: the illustration's size on screen follows.
    const ppu = width / (2 * half * aspect);
    const next = iconTextureSize(ICON * ppu, renderer.getPixelRatio());
    if (next !== texturePx) {
      texturePx = next;
      paintIcons();
    }
  }

  function resize(w: number, h: number) {
    width = Math.max(2, w);
    height = Math.max(2, h);
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
    renderer.setSize(width, height, false);
    fit();
  }

  function frame(seconds: number, dt: number): boolean {
    let moving = false;
    for (const t of tiles) {
      const delta = t.liftTarget - t.lift;
      if (Math.abs(delta) > 0.001) {
        t.lift = motion
          ? t.lift + delta * (1 - Math.exp(-dt / 0.07))
          : t.liftTarget;
        if (Math.abs(t.liftTarget - t.lift) < 0.001) t.lift = t.liftTarget;
        moving = moving || t.lift !== t.liftTarget;
      }
      t.group.position.y = t.lift;
      const lifted = t.lift / LIFT_ON_HOVER;
      t.shadow.scale.setScalar(1 + lifted * 0.1);
      (t.shadow.material as MeshBasicMaterial).opacity =
        (theme?.dark ? 0.35 : 0.1) * (1 + lifted * 0.4);
    }
    const phase = flowPhase(progress, seconds, motion);
    for (const link of links) {
      link.material.uniforms.uPhase.value = phase;
      link.material.uniforms.uMotion.value = motion ? 1 : 0;
    }
    const swing = orbit(progress, motion, layout?.kind ?? "wide");
    place(swing.azimuth, swing.lift * 40);
    renderer.render(scene, camera);
    return moving;
  }

  function pick(x: number, y: number): string | null {
    ndc.set((x / width) * 2 - 1, -(y / height) * 2 + 1);
    raycaster.setFromCamera(ndc, camera);
    const hit = raycaster.intersectObjects(
      tiles.map((t) => t.body),
      false,
    )[0];
    return hit ? (hit.object.userData.id as string) : null;
  }

  function project(): Projection {
    const at = (x: number, y: number, z: number) =>
      new Vector3(x, y, z).project(camera);
    const px = (v: Vector3) => ((v.x + 1) / 2) * width;
    const py = (v: Vector3) => ((1 - v.y) / 2) * height;
    const d = layout?.tileD ?? 1;
    const nodes = tiles.map((t) => {
      const { x, y, z } = t.group.position;
      const topY = y + TILE.h;
      const front = at(x, topY, z + d / 2);
      const back = at(x, topY, z - d / 2);
      const left = at(x - TILE.w / 2, topY, z);
      const right = at(x + TILE.w / 2, topY, z);
      return {
        id: t.node.id,
        x: px(front),
        y: py(front),
        top: py(back),
        w: Math.abs(px(right) - px(left)),
      };
    });
    const groups = (layout?.plates ?? [])
      .filter((p) => p.drawn)
      .map((p) => {
        const v = at(p.minX + 0.45, 0, p.minZ + 0.2 + (PLATE_LABEL + 0.05) / 2);
        return { id: p.id, x: px(v), y: py(v) };
      });
    const zones = (layout?.zones ?? []).map((zone) => {
      const v = at(zone.minX + 0.45, 0, zone.minZ + 0.58);
      return { id: zone.id, x: px(v), y: py(v) };
    });
    const a = at(-ICON / 2, 0, 0);
    const b = at(ICON / 2, 0, 0);
    const area = layout?.open?.area;
    let open: Projection["open"] = null;
    if (area) {
      const corners = [
        at(area.minX, 0, area.minZ),
        at(area.maxX, 0, area.minZ),
        at(area.minX, 0, area.maxZ),
        at(area.maxX, 0, area.maxZ),
      ];
      open = {
        left: Math.min(...corners.map(px)),
        right: Math.max(...corners.map(px)),
        top: Math.min(...corners.map(py)),
        bottom: Math.max(...corners.map(py)),
      };
    }
    const plate = layout?.plates.find((p) => p.drawn);
    const band = plate
      ? Math.abs(px(at(plate.maxX, 0, 0)) - px(at(plate.minX, 0, 0)))
      : 0;
    return { nodes, groups, zones, icon: Math.abs(px(b) - px(a)), open, band };
  }

  return {
    resize,
    setLayout(next) {
      layout = next;
      build();
    },
    setTheme(next) {
      theme = next;
      applyTheme();
    },
    setHover(id) {
      hover = id;
      applyHover();
    },
    setMotion(on) {
      motion = on;
    },
    setProgress(next) {
      progress = next;
    },
    frame,
    pick,
    project,
    iconTexturePx: () => texturePx,
    dispose() {
      clearRoot();
      for (const entry of art.values()) entry.texture.dispose();
      art.clear();
      disc.dispose();
      renderer.dispose();
      renderer.forceContextLoss();
    },
  };
}
