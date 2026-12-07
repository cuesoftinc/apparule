// The runway model for the Runway Walk scene: candidate B (Microsoft Rocketbox
// Business_Female_01, MIT) on her own rig, walking the Rocketbox catwalk, in a
// gown whose skirt is a Blender cloth simulation baked frame by frame. One
// .glb (web/scripts/runway-venue/pack_walker.py) holds her, the walk loop and
// the skirt's frames; `pose(t)` puts her at time t of the loop: the skeleton
// from the clip, the skirt from the two baked frames round t.
import {
  AnimationMixer,
  BufferAttribute,
  BufferGeometry,
  Color,
  DoubleSide,
  DynamicDrawUsage,
  Group,
  LoopRepeat,
  Matrix4,
  Mesh,
  MeshPhysicalMaterial,
  MeshStandardMaterial,
  Quaternion,
  Vector3,
  type Bone,
  type Material,
  type Object3D,
  type SkinnedMesh,
  type Texture,
} from "three";
import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";

export interface WalkerInfo {
  fps: number;
  frames: number;
  /** Metres her root moves forward each frame of the walk, so her planted foot holds still. */
  stepPerFrame: number;
  /** Top of her head in her heels, metres. */
  height: number;
  skirt: {
    verts: number;
    frames: number;
    lo: [number, number, number];
    hi: [number, number, number];
    positions: number;
    index: number;
    indexCount: number;
    uv: number;
  };
}

export interface Walker {
  /** Her root: stands on the runway at her ground point, facing +z. */
  root: Group;
  info: WalkerInfo;
  /** Metres a second her root walks. */
  stride: number;
  /** Seconds the walk loop lasts. */
  period: number;
  /** Every material she is drawn with (the skirt shares the bodice's). */
  materials: Material[];
  /** Poses her at time t of the walk loop (any t: the loop repeats). */
  pose(t: number): void;
  /** Turns her eyes to a point, within what eyes can turn. */
  look(at: Vector3): void;
  /** Her heel and toe on each side, in world space, after `pose`. */
  feet(): { heel: Vector3; toe: Vector3 }[];
  /** Her pelvis in world space, after `pose`. */
  pelvis(): Vector3;
  dispose(): void;
}

/** Decodes frame k of the skirt's quantised positions into `out`. */
export function skirtFrame(
  data: Int16Array,
  info: WalkerInfo["skirt"],
  k: number,
  out: Float32Array,
) {
  const n = info.verts * 3;
  const base = k * n;
  for (let i = 0; i < n; i += 3) {
    for (let c = 0; c < 3; c++) {
      const scale = (info.hi[c] - info.lo[c]) / 65535;
      out[i + c] = info.lo[c] + (data[base + i + c] + 32768) * scale;
    }
  }
}

/** The two baked frames round time t of a loop of `frames` frames at `fps`, and how far between. */
export function loopFrames(t: number, frames: number, fps: number) {
  const f = (((t * fps) % frames) + frames) % frames;
  const i = Math.floor(f);
  return { i, j: (i + 1) % frames, a: f - i };
}

export async function loadWalker(
  url: string,
  signal?: AbortSignal,
): Promise<Walker> {
  const response = await fetch(url, { signal });
  if (!response.ok) throw new Error(`walker HTTP ${response.status}`);
  const buffer = await response.arrayBuffer();
  const gltf = await new GLTFLoader().parseAsync(buffer, "");
  const info = (gltf.parser.json.extras as { apparule_walker?: WalkerInfo })
    ?.apparule_walker;
  if (!info) throw new Error("walker has no apparule_walker extras");
  const view = async (index: number) =>
    (await gltf.parser.getDependency("bufferView", index)) as ArrayBuffer;
  const [positions, index, uv] = await Promise.all([
    view(info.skirt.positions),
    view(info.skirt.index),
    view(info.skirt.uv),
  ]);

  const root = new Group();
  const model = gltf.scene;
  root.add(model);
  const bones = new Map<string, Bone>();
  const materials: Material[] = [];
  let gown: MeshPhysicalMaterial | null = null;
  model.traverse((o: Object3D) => {
    if ((o as Bone).isBone) bones.set(o.name, o as Bone);
    const mesh = o as SkinnedMesh;
    if (!mesh.isMesh) return;
    mesh.castShadow = true;
    mesh.receiveShadow = true;
    mesh.frustumCulled = false;
    if (mesh.morphTargetInfluences) mesh.morphTargetInfluences.fill(0);
    const source = mesh.material as MeshStandardMaterial;
    if (source.name === "gown") {
      // silk-like: a sheen over the print, and both faces drawn where the hem turns; the
      // print's cream is a dyed cloth's white (about 0.7), not a screen's, so a spot never burns it
      gown = new MeshPhysicalMaterial({
        map: source.map,
        color: new Color(0.82, 0.82, 0.82),
        normalMap: source.normalMap,
        roughness: 0.5,
        metalness: 0,
        sheen: 0.45,
        sheenRoughness: 0.4,
        sheenColor: new Color(0xffffff),
        side: DoubleSide,
      });
      source.dispose();
      mesh.material = gown;
    }
    materials.push(mesh.material as Material);
  });

  const skirtInfo = info.skirt;
  const frames = new Int16Array(
    positions,
    0,
    skirtInfo.frames * skirtInfo.verts * 3,
  );
  const geometry = new BufferGeometry();
  const skirtPos = new Float32Array(skirtInfo.verts * 3);
  geometry.setAttribute(
    "position",
    new BufferAttribute(skirtPos, 3).setUsage(DynamicDrawUsage),
  );
  geometry.setAttribute(
    "uv",
    new BufferAttribute(new Float32Array(uv, 0, skirtInfo.verts * 2), 2),
  );
  geometry.setIndex(
    new BufferAttribute(new Uint16Array(index, 0, skirtInfo.indexCount), 1),
  );
  const skirt = new Mesh(
    geometry,
    gown ?? new MeshPhysicalMaterial({ color: 0x223355, side: DoubleSide }),
  );
  if (!gown) materials.push(skirt.material as Material);
  skirt.castShadow = true;
  skirt.receiveShadow = true;
  skirt.frustumCulled = false;
  root.add(skirt);

  const mixer = new AnimationMixer(model);
  const clip = gltf.animations[0];
  const action = mixer.clipAction(clip);
  action.setLoop(LoopRepeat, Infinity);
  action.play();
  const period = info.frames / info.fps;
  const stride = info.stepPerFrame * info.fps;

  const frameA = new Float32Array(skirtPos.length);
  const frameB = new Float32Array(skirtPos.length);
  const bone = (name: string) =>
    bones.get(name.replace(/ /g, "_")) ?? bones.get(name);
  const eyes = ["Bip01 LEye", "Bip01 REye"]
    .map(bone)
    .filter((b): b is Bone => !!b);
  const pelvisBone = bone("Bip01 Pelvis");
  const footBones = (["L", "R"] as const).map((s) => ({
    foot: bone(`Bip01 ${s} Foot`),
    toe: bone(`Bip01 ${s} Toe0`),
  }));
  const eyeRest = eyes.map((e) => e.quaternion.clone());
  // in her bind pose she looks straight ahead (+z): that direction in each eye's own frame
  model.updateMatrixWorld(true);
  const eyeForward = eyes.map((e) =>
    new Vector3(0, 0, 1).transformDirection(
      new Matrix4().copy(e.matrixWorld).invert(),
    ),
  );
  const tmp = new Vector3();
  const q = new Quaternion();
  const inv = new Matrix4();

  return {
    root,
    info,
    stride,
    period,
    materials,
    pose(t: number) {
      const local = ((t % period) + period) % period;
      eyes.forEach((e, k) => e.quaternion.copy(eyeRest[k]));
      mixer.setTime(local);
      const { i, j, a } = loopFrames(local, skirtInfo.frames, info.fps);
      skirtFrame(frames, skirtInfo, i, frameA);
      skirtFrame(frames, skirtInfo, j, frameB);
      for (let k = 0; k < skirtPos.length; k++)
        skirtPos[k] = frameA[k] + (frameB[k] - frameA[k]) * a;
      geometry.attributes.position.needsUpdate = true;
      geometry.computeVertexNormals();
      geometry.computeBoundingSphere();
      root.updateMatrixWorld(true);
    },
    look(at: Vector3) {
      // turn each eye from where it looks in the clip to the point, at most 25 degrees
      eyes.forEach((e, k) => {
        const from = tmp.setFromMatrixPosition(e.matrixWorld);
        inv.copy(e.parent!.matrixWorld).invert();
        const want = at.clone().sub(from).transformDirection(inv);
        const now = eyeForward[k].clone().applyQuaternion(e.quaternion);
        q.setFromUnitVectors(now.normalize(), want.normalize());
        const angle = 2 * Math.acos(Math.min(1, Math.abs(q.w)));
        if (angle > 0.44) q.slerp(new Quaternion(), 1 - 0.44 / angle);
        e.quaternion.premultiply(q);
      });
      root.updateMatrixWorld(true);
    },
    feet() {
      return footBones.map(({ foot, toe }) => ({
        heel: foot
          ? new Vector3().setFromMatrixPosition(foot.matrixWorld)
          : new Vector3(),
        toe: toe
          ? new Vector3().setFromMatrixPosition(toe.matrixWorld)
          : new Vector3(),
      }));
    },
    pelvis() {
      return pelvisBone
        ? new Vector3().setFromMatrixPosition(pelvisBone.matrixWorld)
        : root.position.clone();
    },
    dispose() {
      mixer.stopAllAction();
      geometry.dispose();
      model.traverse((o) => {
        const mesh = o as Mesh;
        if (!mesh.isMesh) return;
        mesh.geometry.dispose();
        const mat = mesh.material as Material & Record<string, unknown>;
        for (const value of Object.values(mat))
          if (value && (value as Texture).isTexture)
            (value as Texture).dispose();
        mat.dispose();
      });
      gown?.dispose();
    },
  };
}
