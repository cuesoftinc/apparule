// The dress of scenes 2 and 3: a cloth grid fitted to the real body's
// cross-sections. Its flat pattern (the sketch sheet) and its draped shape
// share one vertex grid, so the sheet can bend onto the body, and the
// finished dress can sway on the runway.
import {
  BufferAttribute,
  BufferGeometry,
  CanvasTexture,
  Color,
  DoubleSide,
  Group,
  Mesh,
  Matrix4,
  MeshPhysicalMaterial,
  Quaternion,
  MirroredRepeatWrapping,
  SRGBColorSpace,
  Texture,
  TextureLoader,
  Vector3,
} from "three";
import type { Body } from "./body";
import { clamp01, lerp, segment, smooth } from "./scene-math";

export const Y_TOP = 1.33;
export const Y_HEM = 0.06;
const HIP_Y = 0.87;
const TILE = 0.4;

export interface GarmentOptions {
  body: Body;
  fabricUrl: string;
  /** Fewer vertices on phones. */
  lite: boolean;
}

export interface Garment {
  /** Pivot at the hips; the dress hangs from it. */
  pivot: Group;
  mesh: Mesh;
  material: MeshPhysicalMaterial;
  /** 0 shows the sketch sheet, 1 the printed fabric. */
  setFabric(mix: number): void;
  /** The cloths to pick from; the dress shows `a` fading into `b` by `blend`. */
  variants: Texture[];
  setVariant(a: number, b: number, blend: number): void;
  /** A seam running down column `fraction` of the way round, in the garment's frame. */
  seam(fraction: number): Vector3[];
  /** The sheet bends onto the body: `approach` brings it in, `wrap` closes it round. */
  wrap(approach: number, wrap: number): void;
  /**
   * The finished dress follows the body: `lags` map the hips frame of a moment
   * ago (waist down to hem) into the hips frame now, and the legs push the cloth out.
   */
  drive(motion: {
    lags: [Matrix4, Matrix4];
    /** Hip, knee and ankle of each leg in the hips frame; the cloth stays outside them. */
    legs: { hip: Vector3; knee: Vector3; ankle: Vector3 }[];
    time: number;
  }): void;
  dispose(): void;
}

const smoothstep = (a: number, b: number, x: number) =>
  smooth(clamp01((x - a) / (b - a)));

// Pattern sheet drawn in pencil: seams, grain line, notches and the body's own measurements.
function sketchTexture(body: Body): CanvasTexture {
  const size = 1024;
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (ctx) {
    ctx.fillStyle = "#f6f1e7";
    ctx.fillRect(0, 0, size, size);
    ctx.strokeStyle = "rgba(120,110,95,0.16)";
    ctx.lineWidth = 1;
    for (let i = 0; i <= size; i += 32) {
      ctx.beginPath();
      ctx.moveTo(i, 0);
      ctx.lineTo(i, size);
      ctx.moveTo(0, i);
      ctx.lineTo(size, i);
      ctx.stroke();
    }
    const pencil = "rgba(40,36,48,0.95)";
    ctx.strokeStyle = pencil;
    ctx.fillStyle = pencil;
    ctx.lineCap = "round";
    // Seam allowance, drawn as a dashed line inside the cut edge.
    ctx.lineWidth = 5;
    ctx.setLineDash([22, 14]);
    ctx.strokeRect(34, 34, size - 68, size - 68);
    // Centre front.
    ctx.setLineDash([26, 10, 4, 10]);
    ctx.beginPath();
    ctx.moveTo(size / 2, 40);
    ctx.lineTo(size / 2, size - 40);
    ctx.stroke();
    // Waist, hip and hem lines.
    ctx.setLineDash([8, 10]);
    const rows: [number, string][] = [
      [(Y_TOP - 1.0) / (Y_TOP - Y_HEM), "WAIST"],
      [(Y_TOP - 0.82) / (Y_TOP - Y_HEM), "HIP"],
      [(Y_TOP - 0.1) / (Y_TOP - Y_HEM), "HEM"],
    ];
    ctx.font = "700 44px system-ui, sans-serif";
    for (const [v, label] of rows) {
      ctx.beginPath();
      ctx.moveTo(60, v * size);
      ctx.lineTo(size - 60, v * size);
      ctx.stroke();
      ctx.fillText(label, 76, v * size - 12);
    }
    ctx.setLineDash([]);
    // Grain line with arrowheads.
    ctx.lineWidth = 4;
    const gx = size * 0.3;
    ctx.beginPath();
    ctx.moveTo(gx, size * 0.28);
    ctx.lineTo(gx, size * 0.62);
    ctx.moveTo(gx - 14, size * 0.28 + 24);
    ctx.lineTo(gx, size * 0.28);
    ctx.lineTo(gx + 14, size * 0.28 + 24);
    ctx.moveTo(gx - 14, size * 0.62 - 24);
    ctx.lineTo(gx, size * 0.62);
    ctx.lineTo(gx + 14, size * 0.62 - 24);
    ctx.stroke();
    // Notches on the seam lines.
    for (const v of [0.2, 0.45, 0.7]) {
      for (const u of [34, size - 34]) {
        ctx.beginPath();
        ctx.moveTo(u, v * size - 12);
        ctx.lineTo(u + (u < size / 2 ? 18 : -18), v * size);
        ctx.lineTo(u, v * size + 12);
        ctx.stroke();
      }
    }
    // Measurements read from the body, in pencil.
    const m = body.measurements;
    const lines = [
      m.waist_cm ? `waist ${Math.round(m.waist_cm)} cm` : "",
      m.hip_cm ? `hip ${Math.round(m.hip_cm)} cm` : "",
      m.chest_cm ? `bust ${Math.round(m.chest_cm)} cm` : "",
    ].filter(Boolean);
    ctx.font = "600 44px system-ui, sans-serif";
    lines.forEach((line, i) =>
      ctx.fillText(line, size * 0.56, size * (0.3 + i * 0.07)),
    );
    // A quick croquis of the gown in the lower half.
    ctx.lineWidth = 3;
    ctx.beginPath();
    ctx.moveTo(size * 0.62, size * 0.5);
    ctx.bezierCurveTo(
      size * 0.6,
      size * 0.62,
      size * 0.58,
      size * 0.7,
      size * 0.54,
      size * 0.88,
    );
    ctx.moveTo(size * 0.74, size * 0.5);
    ctx.bezierCurveTo(
      size * 0.76,
      size * 0.62,
      size * 0.8,
      size * 0.72,
      size * 0.86,
      size * 0.88,
    );
    ctx.moveTo(size * 0.62, size * 0.5);
    ctx.quadraticCurveTo(size * 0.68, size * 0.46, size * 0.74, size * 0.5);
    ctx.moveTo(size * 0.54, size * 0.88);
    ctx.quadraticCurveTo(size * 0.7, size * 0.93, size * 0.86, size * 0.88);
    ctx.stroke();
  }
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  texture.anisotropy = 4;
  return texture;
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

function loadTexture(url: string): Promise<Texture> {
  return new Promise((resolve, reject) => {
    new TextureLoader().load(url, resolve, undefined, () =>
      reject(new Error(`Fabric failed: ${url}`)),
    );
  });
}

export async function createGarment(opts: GarmentOptions): Promise<Garment> {
  const { body, lite } = opts;
  const cols = lite ? 56 : 96;
  const rows = lite ? 40 : 68;
  const fabric = await loadTexture(opts.fabricUrl);
  fabric.colorSpace = SRGBColorSpace;
  fabric.wrapS = fabric.wrapT = MirroredRepeatWrapping;
  fabric.anisotropy = 8;
  const sketch = sketchTexture(body);
  const variants = [fabric, hueTexture(fabric, 150), hueTexture(fabric, 250)];

  // Body cross-sections at every row, smoothed down the body.
  const ys = Array.from(
    { length: rows + 1 },
    (_, r) => Y_TOP - (r / rows) * (Y_TOP - Y_HEM),
  );
  const rx = new Float32Array(rows + 1);
  const rzF = new Float32Array(rows + 1);
  const rzB = new Float32Array(rows + 1);
  ys.forEach((y, r) => {
    const b = body.band(y);
    rx[r] = b.xmax + 0.014;
    rzF[r] = Math.max(0.06, b.zmax + 0.014);
    rzB[r] = Math.max(0.05, -b.zmin + 0.014);
  });
  const nExp = new Float32Array(rows + 1);
  ys.forEach((y, r) => {
    const f = Math.pow(smoothstep(0.85, 0.06, y), 1.25);
    if (y < HIP_Y + 0.05) {
      rx[r] = Math.max(rx[r], lerp(0.21, 0.4, f));
      rzF[r] = Math.max(rzF[r], lerp(0.16, 0.34, f));
      rzB[r] = Math.max(rzB[r], lerp(0.11, 0.3, f) + 0.16 * f * f);
    }
    nExp[r] = lerp(lerp(2.5, 3.6, smoothstep(HIP_Y, HIP_Y + 0.25, y)), 2.0, f);
  });
  // Dilate first so the bust and hips never poke through, then smooth.
  for (const arr of [rx, rzF, rzB]) {
    const copy = arr.slice();
    for (let r = 0; r <= rows; r++) {
      let m = copy[r];
      for (let k = -2; k <= 2; k++)
        m = Math.max(m, copy[Math.min(rows, Math.max(0, r + k))]);
      arr[r] = m;
    }
  }
  for (let pass = 0; pass < 8; pass++) {
    for (const arr of [rx, rzF, rzB]) {
      const copy = arr.slice();
      for (let r = 1; r < rows; r++)
        arr[r] = (copy[r - 1] + 2 * copy[r] + copy[r + 1]) / 4;
    }
  }
  for (let r = 0; r <= rows; r++) {
    rx[r] += 0.012;
    rzF[r] += 0.016;
    rzB[r] += 0.012;
  }

  const stride = cols + 1;
  const count = stride * (rows + 1);
  const draped = new Float32Array(count * 3);
  const flat = new Float32Array(count * 3);
  const uvFabric = new Float32Array(count * 2);
  const uvSketch = new Float32Array(count * 2);
  const rowLen = new Float32Array(rows + 1);
  const rowFront = new Float32Array(rows + 1);
  for (let r = 0; r <= rows; r++) {
    const n = nExp[r];
    const pts: [number, number][] = [];
    for (let c = 0; c <= cols; c++) {
      const theta = (c / cols - 0.5) * Math.PI * 2;
      const s = Math.sin(theta);
      const co = Math.cos(theta);
      const x = rx[r] * Math.sign(s) * Math.pow(Math.abs(s), 2 / n);
      const z =
        (co >= 0 ? rzF[r] : rzB[r]) *
        Math.sign(co) *
        Math.pow(Math.abs(co), 2 / n);
      pts.push([x, z]);
    }
    const cum = [0];
    for (let c = 1; c <= cols; c++)
      cum.push(
        cum[c - 1] +
          Math.hypot(pts[c][0] - pts[c - 1][0], pts[c][1] - pts[c - 1][1]),
      );
    const total = cum[cols];
    rowLen[r] = total;
    rowFront[r] = rzF[r];
    for (let c = 0; c <= cols; c++) {
      const i = r * stride + c;
      draped[i * 3] = pts[c][0];
      draped[i * 3 + 1] = ys[r];
      draped[i * 3 + 2] = pts[c][1];
      flat[i * 3] = cum[c] - total / 2;
      flat[i * 3 + 1] = ys[r];
      flat[i * 3 + 2] = 0;
      uvFabric[i * 2] = (cum[c] - total / 2) / TILE;
      uvFabric[i * 2 + 1] = (Y_TOP - ys[r]) / TILE;
      uvSketch[i * 2] = cum[c] / total;
      uvSketch[i * 2 + 1] = 1 - (Y_TOP - ys[r]) / (Y_TOP - Y_HEM);
    }
  }
  // Seam at the back is a straight run of the pattern, so the print breaks there as cloth does.

  const indices: number[] = [];
  for (let r = 0; r < rows; r++)
    for (let c = 0; c < cols; c++) {
      const a = r * stride + c;
      const b = a + 1;
      const d = a + stride;
      const e = d + 1;
      indices.push(a, d, b, b, d, e);
    }

  const positions = new Float32Array(draped);
  const geometry = new BufferGeometry();
  const positionAttr = new BufferAttribute(positions, 3);
  positionAttr.setUsage(35048);
  geometry.setAttribute("position", positionAttr);
  geometry.setAttribute("uv", new BufferAttribute(uvFabric, 2));
  geometry.setAttribute("aSketchUv", new BufferAttribute(uvSketch, 2));
  geometry.setIndex(indices);
  geometry.computeVertexNormals();

  const uniforms = {
    uSketchMap: { value: sketch },
    uMix: { value: 1 },
    uFabricB: { value: fabric as Texture },
    uBlend: { value: 0 },
  };
  const material = new MeshPhysicalMaterial({
    map: fabric,
    roughness: 0.62,
    metalness: 0,
    side: DoubleSide,
    sheen: 0.7,
    sheenRoughness: 0.5,
    sheenColor: new Color(0.9, 0.85, 0.8),
    envMapIntensity: 0.85,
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
  mesh.position.y = -HIP_Y;
  const pivot = new Group();
  pivot.position.y = HIP_Y;
  pivot.add(mesh);

  const write = (fn: (r: number, c: number, i: number) => void) => {
    for (let r = 0; r <= rows; r++)
      for (let c = 0; c <= cols; c++) fn(r, c, r * stride + c);
    positionAttr.needsUpdate = true;
    geometry.computeVertexNormals();
  };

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
    seam(fraction) {
      const out: Vector3[] = [];
      const column = Math.round(fraction * cols);
      for (let r = 0; r <= rows; r += 2) {
        const i = r * stride + column;
        out.push(
          new Vector3(
            positions[i * 3],
            positions[i * 3 + 1] - HIP_Y,
            positions[i * 3 + 2],
          ),
        );
      }
      return out;
    },
    wrap(approach, wrapT) {
      const a = smooth(clamp01(approach));
      write((r, c, i) => {
        const dx = draped[i * 3];
        const dy = draped[i * 3 + 1];
        const dz = draped[i * 3 + 2];
        // Top rows close round first; the hem follows.
        const e = smooth(clamp01(wrapT * 1.45 - 0.45 * (r / rows)));
        const L = rowLen[r];
        const s = flat[i * 3] * lerp(0.58, 1, smooth(segment(wrapT, 0, 0.5)));
        const kappa = (e * Math.PI * 2) / L;
        let ax = s;
        let az = 0;
        if (kappa > 1e-4) {
          ax = Math.sin(kappa * s) / kappa;
          az = (Math.cos(kappa * s) - 1) / kappa;
        } else {
          az = (-kappa * s * s) / 2;
        }
        const zFront = rowFront[r];
        let px = ax;
        let py = dy;
        let pz = zFront + az;
        // Cloth floats and ripples while it bends.
        const ripple =
          0.05 *
          Math.sin(Math.PI * e) *
          (1 - a * 0.5) *
          Math.sin(s * 5.2 + wrapT * 9 + r * 0.11);
        pz += ripple;
        py += 0.03 * Math.sin(Math.PI * e) * Math.sin(s * 3 + wrapT * 5);
        // Settle onto the real shape.
        const settle = smooth(segment(e, 0.55, 1));
        px = lerp(px, dx, settle);
        py = lerp(py, dy, settle);
        pz = lerp(pz, dz, settle);
        // The sheet starts beside the body, on a pinned page, and comes in.
        const k = 1 - a;
        const yaw = 0.55 * k;
        const cy = Math.cos(yaw);
        const sy = Math.sin(yaw);
        const ox = px;
        const oz = pz - zFront;
        const gate = 1 - settle;
        px = ox + (ox * (cy - 1) + oz * sy) * gate;
        pz = pz + (-ox * sy + oz * (cy - 1)) * gate;
        px += -0.9 * k * gate;
        pz += 0.5 * k * gate;
        py += 0.1 * Math.sin(Math.PI * a) * gate + 0.04 * k;
        positions[i * 3] = px;
        positions[i * 3 + 1] = py;
        positions[i * 3 + 2] = pz;
      });
    },
    drive({ lags, legs, time }) {
      const frames = lags.map((m) => {
        const q = new Quaternion().setFromRotationMatrix(m);
        const t = new Vector3().setFromMatrixPosition(m);
        q.slerp(new Quaternion(), 0.2);
        const e = new Matrix4().makeRotationFromQuaternion(q).elements;
        return { e, t: t.multiplyScalar(0.3) };
      });
      const place = (
        f: { e: number[]; t: Vector3 },
        x: number,
        y: number,
        z: number,
        out: number[],
      ) => {
        out[0] = f.e[0] * x + f.e[4] * y + f.e[8] * z + f.t.x;
        out[1] = f.e[1] * x + f.e[5] * y + f.e[9] * z + f.t.y;
        out[2] = f.e[2] * x + f.e[6] * y + f.e[10] * z + f.t.z;
      };
      const p1 = [0, 0, 0];
      const p2 = [0, 0, 0];
      const moved = new Float32Array(count * 3);
      const pushed = new Float32Array(count * 3);
      for (let r = 0; r <= rows; r++) {
        for (let c = 0; c <= cols; c++) {
          const i = r * stride + c;
          const dx = draped[i * 3];
          const dy = draped[i * 3 + 1];
          const dz = draped[i * 3 + 2];
          const h = smoothstep(HIP_Y + 0.04, Y_HEM + 0.3, dy);
          const hy = dy - HIP_Y;
          place(frames[0], dx, hy, dz, p1);
          place(frames[1], dx, hy, dz, p2);
          let x: number;
          let y: number;
          let z: number;
          if (h < 0.5) {
            const k = h * 2;
            x = dx + (p1[0] - dx) * k;
            y = hy + (p1[1] - hy) * k;
            z = dz + (p1[2] - dz) * k;
          } else {
            const k = h * 2 - 1;
            x = p1[0] + (p2[0] - p1[0]) * k;
            y = p1[1] + (p2[1] - p1[1]) * k;
            z = p1[2] + (p2[2] - p1[2]) * k;
          }
          const theta = (c / cols - 0.5) * Math.PI * 2;
          const wave =
            0.012 *
            h *
            Math.sin(7 * theta + 4 * time - 5 * h) *
            (0.4 + 0.6 * h);
          x += wave * Math.sin(theta);
          z += wave * Math.cos(theta);
          moved[i * 3] = x;
          moved[i * 3 + 1] = y;
          moved[i * 3 + 2] = z;
          // Keep the cloth outside each leg: the thigh and shin are capsules.
          for (const leg of legs) {
            for (let k = 0; k < 2; k++) {
              const a = k === 0 ? leg.hip : leg.knee;
              const b = k === 0 ? leg.knee : leg.ankle;
              const ra = k === 0 ? 0.14 : 0.1;
              const rb = k === 0 ? 0.1 : 0.07;
              const abx = b.x - a.x;
              const aby = b.y - a.y;
              const abz = b.z - a.z;
              const len2 = abx * abx + aby * aby + abz * abz;
              const u = Math.min(
                1,
                Math.max(
                  0,
                  ((x - a.x) * abx + (y - a.y) * aby + (z - a.z) * abz) / len2,
                ),
              );
              const cx = a.x + abx * u;
              const cy = a.y + aby * u;
              const cz = a.z + abz * u;
              const radius = ra + (rb - ra) * u + 0.03;
              const ex = x - cx;
              const ey = y - cy;
              const ez = z - cz;
              const dist2 = ex * ex + ey * ey + ez * ez;
              if (dist2 < radius * radius) {
                // The cloth is pushed outward from the body's axis until it clears the leg.
                const flat = Math.hypot(x, z);
                const rx = flat > 1e-3 ? x / flat : 0;
                const rz = flat > 1e-3 ? z / flat : 1;
                const along = ex * rx + ez * rz;
                const s =
                  -along +
                  Math.sqrt(
                    Math.max(0, along * along - (dist2 - radius * radius)),
                  );
                x += rx * s;
                z += rz * s;
              }
            }
          }
          pushed[i * 3] = x - moved[i * 3];
          pushed[i * 3 + 1] = y - moved[i * 3 + 1];
          pushed[i * 3 + 2] = z - moved[i * 3 + 2];
        }
      }
      // Spread each push to the neighbours so the cloth bulges instead of denting.
      write((r, c, i) => {
        let sx = 0;
        let sy = 0;
        let sz = 0;
        let sum = 0;
        for (let dr = -1; dr <= 1; dr++) {
          for (let dc = -1; dc <= 1; dc++) {
            const rr = Math.min(rows, Math.max(0, r + dr));
            const cc = Math.min(cols, Math.max(0, c + dc));
            const j = rr * stride + cc;
            const w = (2 - Math.abs(dr)) * (2 - Math.abs(dc));
            sx += pushed[j * 3] * w;
            sy += pushed[j * 3 + 1] * w;
            sz += pushed[j * 3 + 2] * w;
            sum += w;
          }
        }
        const own = Math.max(
          Math.abs(pushed[i * 3]),
          Math.abs(pushed[i * 3 + 1]),
          Math.abs(pushed[i * 3 + 2]),
        );
        const blur = own > 0 ? 0 : 0.9;
        positions[i * 3] =
          moved[i * 3] + pushed[i * 3] * (1 - blur) + (sx / sum) * blur;
        positions[i * 3 + 1] =
          moved[i * 3 + 1] +
          pushed[i * 3 + 1] * (1 - blur) +
          (sy / sum) * blur +
          HIP_Y;
        positions[i * 3 + 2] =
          moved[i * 3 + 2] + pushed[i * 3 + 2] * (1 - blur) + (sz / sum) * blur;
      });
    },
    dispose() {
      geometry.dispose();
      material.dispose();
      variants.forEach((v) => v.dispose());
      sketch.dispose();
    },
  };
}
