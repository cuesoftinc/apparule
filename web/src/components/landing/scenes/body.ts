// The real body of the scenes: the pipeline's glb, lit like the body viewer,
// given a procedural skeleton (the glb has none) so the runway can walk it.
import {
  Bone,
  BufferAttribute,
  Group,
  Material,
  Mesh,
  Object3D,
  Plane,
  Skeleton,
  SkinnedMesh,
  Vector3,
} from "three";
import { mergeGeometries } from "three/examples/jsm/utils/BufferGeometryUtils.js";
import {
  loadGltf,
  toPhysical,
  tuneHair,
  tuneSkin,
} from "@/components/body-viewer/bodyScene";
import { smooth } from "./scene-math";

export interface BodyBones {
  hips: Bone;
  thighL: Bone;
  shinL: Bone;
  footL: Bone;
  thighR: Bone;
  shinR: Bone;
  footR: Bone;
  armL: Bone;
  armR: Bone;
  forearmL: Bone;
  forearmR: Bone;
}

export interface Band {
  xmax: number;
  zmin: number;
  zmax: number;
}

export interface Body {
  /** Stands on y = 0 at the origin, facing +Z. */
  root: Group;
  bones: BodyBones;
  /** Every mesh of the body, hair and eyes included. */
  parts: SkinnedMesh[];
  /** The skin mesh. */
  skin: SkinnedMesh;
  /** The fitted t-shirt and shorts. */
  clothes: SkinnedMesh[];
  height: number;
  measurements: Record<string, number>;
  /** Rest positions of the skin and the clothes over it. */
  rest: Float32Array;
  /** Extent of the torso and legs in a thin band of the skin at height `y`. */
  band(y: number): Band;
  /** Closed loop round the torso at height `y`, from the skin mesh. */
  loop(y: number, xLimit: number, points?: number): Vector3[];
  /** Keeps the body below `constant` metres; the scenes move it, 100 shows everything. */
  clip: Plane;
  /** Back to the bind pose. */
  reset(): void;
  dispose(): void;
}

const HIP_Y = 0.87;
const KNEE_Y = 0.47;
const ANKLE_Y = 0.075;
const HIP_X = 0.085;
// The glb's left arm: upper arm out and down, forearm down and forward.
const SHOULDER = new Vector3(0.19, 1.33, 0.02);
const ELBOW = new Vector3(0.4, 1.12, 0.04);
const WRIST = new Vector3(0.525, 0.88, 0.26);
const UPPER = ELBOW.clone().sub(SHOULDER);
const FORE = WRIST.clone().sub(ELBOW);
/** Rest directions of the left upper arm and forearm; the right arm mirrors x. */
export const ARM_REST = {
  upper: UPPER.clone().normalize(),
  fore: FORE.clone().normalize(),
};

const smoothstep = (edge0: number, edge1: number, x: number) => {
  const t = Math.min(1, Math.max(0, (x - edge0) / (edge1 - edge0)));
  return smooth(t);
};

function makeBone(name: string, x: number, y: number, z: number): Bone {
  const bone = new Bone();
  bone.name = name;
  bone.position.set(x, y, z);
  return bone;
}

function buildBones(): { bones: BodyBones; list: Bone[] } {
  const hips = makeBone("hips", 0, HIP_Y, 0);
  const thighL = makeBone("thighL", HIP_X, 0, 0);
  const shinL = makeBone("shinL", 0, KNEE_Y - HIP_Y, 0);
  const footL = makeBone("footL", 0, ANKLE_Y - KNEE_Y, 0);
  const thighR = makeBone("thighR", -HIP_X, 0, 0);
  const shinR = makeBone("shinR", 0, KNEE_Y - HIP_Y, 0);
  const footR = makeBone("footR", 0, ANKLE_Y - KNEE_Y, 0);
  const armL = makeBone("armL", SHOULDER.x, SHOULDER.y - HIP_Y, SHOULDER.z);
  const armR = makeBone("armR", -SHOULDER.x, SHOULDER.y - HIP_Y, SHOULDER.z);
  const elbow = ELBOW;
  const forearmL = makeBone(
    "forearmL",
    elbow.x - SHOULDER.x,
    elbow.y - SHOULDER.y,
    elbow.z - SHOULDER.z,
  );
  const forearmR = makeBone(
    "forearmR",
    -(elbow.x - SHOULDER.x),
    elbow.y - SHOULDER.y,
    elbow.z - SHOULDER.z,
  );
  armL.add(forearmL);
  armR.add(forearmR);
  hips.add(thighL, thighR, armL, armR);
  thighL.add(shinL);
  shinL.add(footL);
  thighR.add(shinR);
  shinR.add(footR);
  return {
    bones: {
      hips,
      thighL,
      shinL,
      footL,
      thighR,
      shinR,
      footR,
      armL,
      armR,
      forearmL,
      forearmR,
    },
    list: [
      hips,
      thighL,
      shinL,
      footL,
      thighR,
      shinR,
      footR,
      armL,
      armR,
      forearmL,
      forearmR,
    ],
  };
}

// Distance from a point to a segment and the fraction along it.
function segment(
  point: Vector3,
  from: Vector3,
  edge: Vector3,
  out: { t: number; d: number },
) {
  const length2 = edge.lengthSq();
  const rx = point.x - from.x;
  const ry = point.y - from.y;
  const rz = point.z - from.z;
  const t = Math.min(
    1,
    Math.max(0, (rx * edge.x + ry * edge.y + rz * edge.z) / length2),
  );
  out.t = t;
  out.d = Math.hypot(rx - edge.x * t, ry - edge.y * t, rz - edge.z * t);
}

const BISECTOR = ARM_REST.upper.clone().add(ARM_REST.fore).normalize();
const upperHit = { t: 0, d: 0 };
const foreHit = { t: 0, d: 0 };

// Weights of one skin vertex: legs by height and side, arms by distance to the arm's two segments.
function skinWeights(
  x: number,
  y: number,
  z: number,
  point: Vector3,
): [number, number][] {
  const out = new Map<number, number>();
  const add = (bone: number, w: number) => {
    if (w > 0.001) out.set(bone, (out.get(bone) ?? 0) + w);
  };
  const side = smoothstep(-0.03, 0.03, x);
  const leg = smoothstep(HIP_Y + 0.07, HIP_Y - 0.08, y);
  const shin = smoothstep(KNEE_Y + 0.08, KNEE_Y - 0.08, y);
  const foot = smoothstep(ANKLE_Y + 0.05, ANKLE_Y - 0.012, y);

  const ax = x >= 0 ? 1 : -1;
  point.set(Math.abs(x), y, z);
  segment(point, SHOULDER, UPPER, upperHit);
  segment(point, ELBOW, FORE, foreHit);
  const distance = Math.min(upperHit.d, foreHit.d);
  // Past the shoulder joint the arm takes over from the torso.
  const out0 = point.clone().sub(SHOULDER).dot(ARM_REST.upper);
  const arm =
    (1 - smoothstep(0.06, 0.14, distance)) * smoothstep(0.0, 0.2, out0);
  // The elbow blends the two bones across the plane that bisects the bend.
  const beyond = point.clone().sub(ELBOW).dot(BISECTOR);
  const forearm = smoothstep(-0.04, 0.04, beyond);

  const rest = 1 - arm;
  const legW = leg * rest;
  const thighW = legW * (1 - shin);
  const shinW = legW * shin * (1 - foot);
  const footW = legW * shin * foot;
  add(0, rest - legW);
  add(1, thighW * side);
  add(4, thighW * (1 - side));
  add(2, shinW * side);
  add(5, shinW * (1 - side));
  add(3, footW * side);
  add(6, footW * (1 - side));
  add(ax > 0 ? 7 : 8, arm * (1 - forearm));
  add(ax > 0 ? 9 : 10, arm * forearm);
  return [...out.entries()];
}

function bindPart(
  mesh: Mesh,
  skeleton: Skeleton,
  weights: ((i: number) => [number, number][]) | null,
): SkinnedMesh {
  const geometry = mesh.geometry;
  const count = geometry.getAttribute("position").count;
  const index = new Uint16Array(count * 4);
  const weight = new Float32Array(count * 4);
  for (let i = 0; i < count; i++) {
    const list = weights ? weights(i) : [[0, 1] as [number, number]];
    list.sort((a, b) => b[1] - a[1]);
    const top = list.slice(0, 4);
    const sum = top.reduce((s, [, w]) => s + w, 0) || 1;
    top.forEach(([bone, w], k) => {
      index[i * 4 + k] = bone;
      weight[i * 4 + k] = w / sum;
    });
  }
  geometry.setAttribute("skinIndex", new BufferAttribute(index, 4));
  geometry.setAttribute("skinWeight", new BufferAttribute(weight, 4));
  const skinned = new SkinnedMesh(geometry, mesh.material);
  skinned.name = mesh.name;
  skinned.castShadow = mesh.castShadow;
  skinned.receiveShadow = mesh.receiveShadow;
  skinned.frustumCulled = false;
  return skinned;
}

const SKIN_MATERIALS = new Set(["skin", "skin_head"]);

const materialsOf = (mesh: Mesh): Material[] =>
  Array.isArray(mesh.material) ? mesh.material : [mesh.material];

/**
 * The parts of the body are found by their material, never by a mesh name:
 * a glb mesh with two primitives (the skin and the head, since the baseline
 * heads of the 13 Dec models) comes out of GLTFLoader as a group whose meshes
 * are renamed `body_1`, `body_2`, so no mesh is called "body" any more. The
 * skin and the head are joined into one mesh with a material group each, as
 * the single-primitive body they replace was.
 */
export function joinSkin(meshes: Mesh[]): Mesh[] {
  const parts = meshes.filter((mesh) =>
    materialsOf(mesh).some((m) => SKIN_MATERIALS.has(m.name)),
  );
  if (parts.length === 0)
    throw new Error(
      `The body model has no skin mesh (meshes: ${meshes.map((m) => m.name).join(", ")}).`,
    );
  const rest = meshes.filter((mesh) => !parts.includes(mesh));
  if (parts.length === 1) return [parts[0], ...rest];
  const geometry = mergeGeometries(
    parts.map((part) => part.geometry),
    true,
  );
  if (!geometry)
    throw new Error("The body model's skin and head cannot be joined.");
  parts.forEach((part) => part.geometry.dispose());
  const joined = new Mesh(
    geometry,
    parts.flatMap((part) => materialsOf(part)),
  );
  joined.name = "body";
  return [joined, ...rest];
}

/** The app's men and neutral models carry their measurement rings as an unlit mesh; the landing draws its own rings. */
function bakedRing(mesh: Mesh): boolean {
  const list = Array.isArray(mesh.material) ? mesh.material : [mesh.material];
  return list.some((m) => m.name === "measurement_ring");
}

export async function loadBody(
  url: string,
  signal?: AbortSignal,
  ready?: () => Promise<void>,
): Promise<Body> {
  const model = await loadGltf(url, signal, ready);
  await ready?.();
  const apparule = (model.userData?.apparule ?? {}) as {
    measurements?: Record<string, number>;
  };

  const found: Mesh[] = [];
  model.traverse((o: Object3D) => {
    if ((o as Mesh).isMesh && !bakedRing(o as Mesh)) found.push(o as Mesh);
  });
  const meshes = joinSkin(found);

  const clip = new Plane(new Vector3(0, -1, 0), 100);
  const root = new Group();
  root.name = "landing-body";
  const { bones, list } = buildBones();
  root.add(bones.hips);
  root.updateMatrixWorld(true);
  const skeleton = new Skeleton(list);

  const scratch = new Vector3();

  const parts: SkinnedMesh[] = [];
  const clothes: SkinnedMesh[] = [];
  let skin: SkinnedMesh | null = null;
  let rest = new Float32Array(0);
  for (const mesh of meshes) {
    const materials = (
      Array.isArray(mesh.material) ? mesh.material : [mesh.material]
    ).map((m) => {
      const physical = toPhysical(m);
      if (SKIN_MATERIALS.has(physical.name)) {
        tuneSkin(physical);
      }
      if (physical.name === "cloth") {
        physical.color.multiplyScalar(0.82);
        physical.roughness = 0.88;
      }
      if (physical.name.startsWith("hair")) tuneHair(physical);
      return physical;
    });
    materials.forEach((m) => {
      m.clippingPlanes = [clip];
      m.clipShadows = true;
    });
    mesh.material = materials.length === 1 ? materials[0] : materials;
    const isSkin = mesh === meshes[0];
    const isCloth = materials.some((m) => m.name === "cloth");
    const position = mesh.geometry.getAttribute("position");
    if (isSkin || isCloth) {
      const own = new Float32Array(position.array as Float32Array);
      const merged = new Float32Array(rest.length + own.length);
      merged.set(rest);
      merged.set(own, rest.length);
      rest = merged;
    }
    const bound = bindPart(
      mesh,
      skeleton,
      isSkin || isCloth
        ? (i) =>
            skinWeights(
              position.getX(i),
              position.getY(i),
              position.getZ(i),
              scratch,
            )
        : null,
    );
    bound.castShadow = true;
    bound.receiveShadow = true;
    root.add(bound);
    bound.bind(skeleton);
    parts.push(bound);
    if (isSkin) skin = bound;
    if (isCloth) clothes.push(bound);
  }
  if (!skin) throw new Error("The body model has no skin mesh.");
  const skinMesh = skin;

  const bandCache = new Map<number, Band>();
  const band = (y: number): Band => {
    const key = Math.round(y * 1000);
    const cached = bandCache.get(key);
    if (cached) return cached;
    const limit = y > HIP_Y + 0.02 ? 0.2 : 0.3;
    let xmax = 0;
    let zmin = Infinity;
    let zmax = -Infinity;
    for (let i = 0; i < rest.length; i += 3) {
      if (Math.abs(rest[i + 1] - y) > 0.014) continue;
      const x = Math.abs(rest[i]);
      if (x > limit) continue;
      xmax = Math.max(xmax, x);
      zmin = Math.min(zmin, rest[i + 2]);
      zmax = Math.max(zmax, rest[i + 2]);
    }
    if (!isFinite(zmin)) {
      zmin = -0.05;
      zmax = 0.1;
      xmax = 0.15;
    }
    const result = { xmax, zmin, zmax };
    bandCache.set(key, result);
    return result;
  };

  const loop = (y: number, xLimit: number, points = 96): Vector3[] => {
    const sectors = 48;
    const radii = new Array<number>(sectors).fill(0);
    const { zmin, zmax } = band(y);
    const cz = (zmin + zmax) / 2;
    for (let i = 0; i < rest.length; i += 3) {
      if (Math.abs(rest[i + 1] - y) > 0.016 || Math.abs(rest[i]) > xLimit)
        continue;
      const dx = rest[i];
      const dz = rest[i + 2] - cz;
      const angle = Math.atan2(dx, dz);
      const r = Math.hypot(dx, dz);
      const center = ((angle + Math.PI) / (2 * Math.PI)) * sectors;
      for (let k = -1; k <= 1; k++) {
        const s = (Math.round(center) + k + sectors * 4) % sectors;
        radii[s] = Math.max(radii[s], r * (1 - Math.abs(k) * 0.02));
      }
    }
    for (let pass = 0; pass < 2; pass++) {
      const copy = radii.slice();
      for (let s = 0; s < sectors; s++) {
        radii[s] =
          (copy[(s + sectors - 1) % sectors] +
            2 * copy[s] +
            copy[(s + 1) % sectors]) /
          4;
      }
    }
    const out: Vector3[] = [];
    for (let i = 0; i <= points; i++) {
      const f = (i / points) * sectors;
      const a = Math.floor(f) % sectors;
      const b = (a + 1) % sectors;
      const r = radii[a] + (radii[b] - radii[a]) * (f - Math.floor(f)) + 0.004;
      const angle = (i / points) * Math.PI * 2 - Math.PI;
      out.push(new Vector3(Math.sin(angle) * r, y, cz + Math.cos(angle) * r));
    }
    return out;
  };

  const reset = () => {
    clip.constant = 100;
    for (const bone of list) {
      bone.rotation.set(0, 0, 0);
    }
    bones.hips.position.set(0, HIP_Y, 0);
    bones.thighL.position.set(HIP_X, 0, 0);
    bones.thighR.position.set(-HIP_X, 0, 0);
    root.position.set(0, 0, 0);
    root.rotation.set(0, 0, 0);
  };

  const box = skinMesh.geometry.boundingBox ?? null;
  skinMesh.geometry.computeBoundingBox();
  const height = (skinMesh.geometry.boundingBox ?? box)?.max.y ?? 1.72;

  return {
    root,
    bones,
    parts,
    skin: skinMesh,
    clothes,
    height,
    measurements: apparule.measurements ?? {},
    rest,
    band,
    loop,
    clip,
    reset,
    dispose() {
      for (const part of parts) {
        part.geometry.dispose();
        const mats = Array.isArray(part.material)
          ? part.material
          : [part.material];
        mats.forEach((m: Material) => {
          const record = m as unknown as Record<string, unknown>;
          for (const key of Object.keys(record)) {
            const value = record[key] as {
              isTexture?: boolean;
              dispose?: () => void;
            };
            if (value && value.isTexture) value.dispose?.();
          }
          m.dispose();
        });
        part.skeleton?.dispose();
      }
    },
  };
}
