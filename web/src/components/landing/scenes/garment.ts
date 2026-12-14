// The dress of the garment scene: the draped gown baked from a GarmentCode
// pattern and a GPU cloth simulation on the chosen body (garment-drape.glb), its
// pattern sheet laid flat, the box position the pieces start from and the
// simulation's keyframes as they fall and settle (garment-motion.bin).
import {
  BufferAttribute,
  CanvasTexture,
  Color,
  DoubleSide,
  Group,
  Mesh,
  MeshPhysicalMaterial,
  MirroredRepeatWrapping,
  Object3D,
  RepeatWrapping,
  SRGBColorSpace,
  Texture,
  TextureLoader,
  Vector2,
} from "three";
import type { BufferGeometry } from "three";
import { loadGltf } from "@/components/body-viewer/bodyScene";
import { clamp01, smooth } from "./scene-math";

/** Where the flat pattern sheet hangs, left of the body, and how far the pieces travel to the body. */
const SHEET_X = -0.95;
const SHEET_Y = 0.8;
const MOTION_MAGIC = 0x544f4d47; // "GMOT"
const MOTION_HEADER = 28;

export interface GarmentOptions {
  fabricUrl: string;
  sketchUrl: string;
  modelUrl: string;
  motionUrl: string;
  signal?: AbortSignal;
  /** Awaited before each heavy step; resolves when the page can spare the main thread. */
  ready?: () => Promise<void>;
}

export interface Garment {
  /** Holds the gown; its parts are placed in the body's own frame. */
  pivot: Group;
  mesh: Mesh;
  material: MeshPhysicalMaterial;
  /** 0 shows the pencil pattern sheet, 1 the printed fabric. */
  setFabric(mix: number): void;
  /** The cloths to pick from; the dress shows `a` fading into `b` by `blend`. */
  variants: Texture[];
  setVariant(a: number, b: number, blend: number): void;
  /** The pieces rise off the sheet and come to the body (`approach`), then fall and settle on it as the simulation ran (`settle`). */
  drape(approach: number, settle: number): void;
  dispose(): void;
}

// The same print in another colourway: hue rotated pixel by pixel (no canvas filter, which Safari lacks).
function hueTexture(source: Texture, degrees: number): CanvasTexture {
  const image = source.image as CanvasImageSource & {
    width: number;
    height: number;
  };
  const size = 512;
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (ctx) {
    ctx.drawImage(image, 0, 0, size, size);
    const data = ctx.getImageData(0, 0, size, size);
    const a = (degrees * Math.PI) / 180;
    const c = Math.cos(a);
    const sn = Math.sin(a);
    const m = [
      0.213 + c * 0.787 - sn * 0.213,
      0.715 - c * 0.715 - sn * 0.715,
      0.072 - c * 0.072 + sn * 0.928,
      0.213 - c * 0.213 + sn * 0.143,
      0.715 + c * 0.285 + sn * 0.14,
      0.072 - c * 0.072 - sn * 0.283,
      0.213 - c * 0.213 - sn * 0.787,
      0.715 - c * 0.715 + sn * 0.715,
      0.072 + c * 0.928 + sn * 0.072,
    ];
    const d = data.data;
    for (let i = 0; i < d.length; i += 4) {
      const r = d[i];
      const g = d[i + 1];
      const b = d[i + 2];
      d[i] = Math.min(255, Math.max(0, m[0] * r + m[1] * g + m[2] * b));
      d[i + 1] = Math.min(255, Math.max(0, m[3] * r + m[4] * g + m[5] * b));
      d[i + 2] = Math.min(255, Math.max(0, m[6] * r + m[7] * g + m[8] * b));
    }
    ctx.putImageData(data, 0, 0);
  }
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  texture.wrapS = texture.wrapT = MirroredRepeatWrapping;
  texture.anisotropy = 8;
  return texture;
}

// Soft cotton weave as a normal map: a woven height field, one tile of eight threads.
function weaveNormal(): CanvasTexture {
  const size = 128;
  const height = new Float32Array(size * size);
  for (let y = 0; y < size; y++)
    for (let x = 0; x < size; x++) {
      const warp = Math.sin((x / size) * Math.PI * 16);
      const weft = Math.sin((y / size) * Math.PI * 16);
      const over = (Math.floor(x / 8) + Math.floor(y / 8)) % 2 === 0;
      const grain = Math.sin(((x * 7 + y * 13) % size) * 0.31) * 0.05;
      height[y * size + x] = (over ? warp : weft) * 0.5 + grain;
    }
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (ctx) {
    const image = ctx.createImageData(size, size);
    const at = (x: number, y: number) =>
      height[((y + size) % size) * size + ((x + size) % size)];
    for (let y = 0; y < size; y++)
      for (let x = 0; x < size; x++) {
        const dx = (at(x + 1, y) - at(x - 1, y)) * 2.2;
        const dy = (at(x, y + 1) - at(x, y - 1)) * 2.2;
        const len = Math.hypot(dx, dy, 1);
        const i = (y * size + x) * 4;
        image.data[i] = Math.round(((-dx / len) * 0.5 + 0.5) * 255);
        image.data[i + 1] = Math.round(((dy / len) * 0.5 + 0.5) * 255);
        image.data[i + 2] = Math.round(((1 / len) * 0.5 + 0.5) * 255);
        image.data[i + 3] = 255;
      }
    ctx.putImageData(image, 0, 0);
  }
  const texture = new CanvasTexture(canvas);
  texture.wrapS = texture.wrapT = RepeatWrapping;
  texture.repeat.set(12, 12);
  texture.anisotropy = 8;
  return texture;
}

function loadTexture(url: string): Promise<Texture> {
  return new Promise((resolve, reject) => {
    new TextureLoader().load(url, resolve, undefined, () =>
      reject(new Error(`Fabric failed: ${url}`)),
    );
  });
}

interface Motion {
  /** Frame 0 is the flat sheet, frame 1 the pieces in place round the body, the rest the simulation. */
  frames: Float32Array;
  count: number;
  vertices: number;
}

async function loadMotion(url: string, signal?: AbortSignal): Promise<Motion> {
  const response = await fetch(url, { signal });
  if (!response.ok) throw new Error(`Garment motion failed: ${url}`);
  const buffer = await response.arrayBuffer();
  const view = new DataView(buffer);
  if (view.getUint32(0, true) !== MOTION_MAGIC)
    throw new Error(`Garment motion is not a motion file: ${url}`);
  const count = view.getUint32(4, true);
  const vertices = view.getUint32(8, true);
  const step = view.getFloat32(12, true);
  const origin = [
    view.getFloat32(16, true),
    view.getFloat32(20, true),
    view.getFloat32(24, true),
  ];
  const packed = new Int16Array(buffer, MOTION_HEADER, count * vertices * 3);
  const frames = new Float32Array(packed.length);
  for (let i = 0; i < packed.length; i++)
    frames[i] = origin[i % 3] + packed[i] * step;
  return { frames, count, vertices };
}

function findMesh(root: Object3D): Mesh {
  let found: Mesh | null = null;
  root.traverse((o) => {
    if (!found && (o as Mesh).isMesh) found = o as Mesh;
  });
  if (!found) throw new Error("Garment model has no mesh");
  return found;
}

export async function createGarment(opts: GarmentOptions): Promise<Garment> {
  const [fabric, sketch, root, motion] = await Promise.all([
    loadTexture(opts.fabricUrl),
    loadTexture(opts.sketchUrl),
    loadGltf(opts.modelUrl, opts.signal, opts.ready),
    loadMotion(opts.motionUrl, opts.signal),
  ]);
  await opts.ready?.();
  fabric.colorSpace = SRGBColorSpace;
  fabric.wrapS = fabric.wrapT = MirroredRepeatWrapping;
  fabric.anisotropy = 8;
  sketch.colorSpace = SRGBColorSpace;
  sketch.anisotropy = 8;
  const variants = [fabric, hueTexture(fabric, 150), hueTexture(fabric, 250)];

  const source = findMesh(root);
  const geometry = source.geometry as BufferGeometry;
  const positionAttr = geometry.getAttribute("position") as BufferAttribute;
  const normalAttr = geometry.getAttribute("normal") as BufferAttribute;
  const layoutUv = geometry.getAttribute("uv1") as BufferAttribute | undefined;
  const weldAttr = geometry.getAttribute("_weld") as
    BufferAttribute | undefined;
  const indexAttr = geometry.getIndex();
  if (!layoutUv || !weldAttr || !indexAttr)
    throw new Error("Garment model lacks its layout uv, weld or index");
  const count = positionAttr.count;
  if (motion.vertices !== count)
    throw new Error("Garment motion does not match the garment model");
  geometry.setAttribute("aSketchUv", layoutUv);
  geometry.deleteAttribute("uv1");
  positionAttr.setUsage(35048);
  normalAttr.setUsage(35048);

  const weld = Uint16Array.from(weldAttr.array as ArrayLike<number>);
  geometry.deleteAttribute("_weld");
  let welded = 0;
  for (let i = 0; i < weld.length; i++) welded = Math.max(welded, weld[i] + 1);
  const index = indexAttr.array as Uint32Array | Uint16Array;
  const accum = new Float32Array(welded * 3);

  // Height of each piece's vertex in place round the body: the top of the gown leaves the sheet first.
  const stride = count * 3;
  const place = motion.frames.subarray(stride, stride * 2);
  let low = Infinity;
  let high = -Infinity;
  for (let i = 0; i < count; i++) {
    low = Math.min(low, place[i * 3 + 1]);
    high = Math.max(high, place[i * 3 + 1]);
  }
  const height = new Float32Array(count);
  for (let i = 0; i < count; i++)
    height[i] = (place[i * 3 + 1] - low) / Math.max(high - low, 1e-6);

  const recomputeNormals = (pos: Float32Array) => {
    accum.fill(0);
    for (let f = 0; f < index.length; f += 3) {
      const a = index[f] * 3;
      const b = index[f + 1] * 3;
      const c = index[f + 2] * 3;
      const e1x = pos[b] - pos[a];
      const e1y = pos[b + 1] - pos[a + 1];
      const e1z = pos[b + 2] - pos[a + 2];
      const e2x = pos[c] - pos[a];
      const e2y = pos[c + 1] - pos[a + 1];
      const e2z = pos[c + 2] - pos[a + 2];
      const nx = e1y * e2z - e1z * e2y;
      const ny = e1z * e2x - e1x * e2z;
      const nz = e1x * e2y - e1y * e2x;
      for (const v of [index[f], index[f + 1], index[f + 2]]) {
        const w = weld[v] * 3;
        accum[w] += nx;
        accum[w + 1] += ny;
        accum[w + 2] += nz;
      }
    }
    const normals = normalAttr.array as Float32Array;
    for (let i = 0; i < count; i++) {
      const w = weld[i] * 3;
      const len = Math.hypot(accum[w], accum[w + 1], accum[w + 2]) || 1;
      normals[i * 3] = accum[w] / len;
      normals[i * 3 + 1] = accum[w + 1] / len;
      normals[i * 3 + 2] = accum[w + 2] / len;
    }
    normalAttr.needsUpdate = true;
  };

  const uniforms = {
    uSketchMap: { value: sketch as Texture },
    uMix: { value: 1 },
    uFabricB: { value: fabric as Texture },
    uBlend: { value: 0 },
  };
  const material = new MeshPhysicalMaterial({
    map: fabric,
    metalness: 0,
    side: DoubleSide,
    roughness: 0.6,
    normalMap: weaveNormal(),
    normalScale: new Vector2(0.45, 0.45),
    sheen: 0.12,
    sheenRoughness: 0.55,
    sheenColor: new Color(0.5, 0.58, 0.9),
    envMapIntensity: 0.7,
    color: new Color(0.82, 0.82, 0.86),
  });
  material.onBeforeCompile = (shader) => {
    shader.uniforms.uSketchMap = uniforms.uSketchMap;
    shader.uniforms.uMix = uniforms.uMix;
    shader.uniforms.uFabricB = uniforms.uFabricB;
    shader.uniforms.uBlend = uniforms.uBlend;
    shader.vertexShader = shader.vertexShader
      .replace(
        "#include <common>",
        "#include <common>\nattribute vec2 aSketchUv;\nvarying vec2 vSketchUv;",
      )
      .replace(
        "#include <uv_vertex>",
        "#include <uv_vertex>\nvSketchUv = aSketchUv;",
      );
    shader.fragmentShader = shader.fragmentShader
      .replace(
        "#include <common>",
        "#include <common>\nuniform sampler2D uSketchMap;\nuniform sampler2D uFabricB;\nuniform float uBlend;\nuniform float uMix;\nvarying vec2 vSketchUv;",
      )
      .replace(
        "#include <map_fragment>",
        `#ifdef USE_MAP
	vec4 sampledDiffuseColor = mix( texture2D( uSketchMap, vSketchUv ), mix( texture2D( map, vMapUv ), texture2D( uFabricB, vMapUv ), uBlend ), uMix );
	diffuseColor *= sampledDiffuseColor;
#endif`,
      );
  };
  material.customProgramCacheKey = () => "garment-sketch-mix";

  const mesh = new Mesh(geometry, material);
  mesh.castShadow = true;
  mesh.receiveShadow = true;
  mesh.frustumCulled = false;
  const pivot = new Group();
  pivot.add(mesh);

  const positions = positionAttr.array as Float32Array;
  const keys = motion.count - 1;
  let drawn = "";
  const frame = (k: number) =>
    motion.frames.subarray(k * stride, (k + 1) * stride);

  return {
    pivot,
    mesh,
    material,
    setFabric(mix) {
      uniforms.uMix.value = mix;
    },
    variants,
    setVariant(a, b, blend) {
      material.map = variants[a];
      uniforms.uFabricB.value = variants[b];
      uniforms.uBlend.value = blend;
    },
    drape(approach, settle) {
      const stamp = `${approach.toFixed(4)}|${settle.toFixed(4)}`;
      if (stamp === drawn) return;
      drawn = stamp;
      // The simulation's own frames, one after another: the gown falls, swings and comes to rest.
      const at = clamp01(settle) * (keys - 1);
      const k0 = Math.floor(at);
      const k1 = Math.min(k0 + 1, keys - 1);
      const w = smooth(at - k0);
      const from = frame(1 + k0);
      const to = frame(1 + k1);
      for (let i = 0; i < stride; i++)
        positions[i] = from[i] + (to[i] - from[i]) * w;
      // The pieces rise off the sheet hanging left of the body, top first, and travel to wherever the simulation has them.
      const a = clamp01(approach);
      if (a < 1) {
        const sheet = frame(0);
        for (let i = 0; i < count; i++) {
          const t = smooth(clamp01(a * 1.5 - 0.5 * (1 - height[i])));
          const arc = Math.sin(Math.PI * t);
          const o = i * 3;
          const fx = sheet[o] + SHEET_X;
          const fy = sheet[o + 1] + SHEET_Y;
          positions[o] = fx + (positions[o] - fx) * t;
          positions[o + 1] = fy + (positions[o + 1] - fy) * t + 0.06 * arc;
          positions[o + 2] =
            sheet[o + 2] + (positions[o + 2] - sheet[o + 2]) * t + 0.3 * arc;
        }
      }
      positionAttr.needsUpdate = true;
      recomputeNormals(positions);
    },
    dispose() {
      geometry.dispose();
      material.normalMap?.dispose();
      material.dispose();
      variants.forEach((v) => v.dispose());
      sketch.dispose();
    },
  };
}
