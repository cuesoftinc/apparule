// Scene 3, a runway walk: a motion-capture model walks a lit runway toward the
// camera, turns away and back, and stops in a pose with her hand on her hip.
// Scroll is the clock: the baked mocap cycle is played with an AnimationMixer
// at scroll time, the root advances at the cycle's own speed so the feet stay
// planted, and the dress follows the hips a moment later.
import {
  AmbientLight,
  BoxGeometry,
  Color,
  DirectionalLight,
  DoubleSide,
  Fog,
  Group,
  Matrix4,
  Mesh,
  MeshBasicMaterial,
  MeshPhysicalMaterial,
  MeshStandardMaterial,
  PerspectiveCamera,
  PlaneGeometry,
  PointLight,
  Quaternion,
  Scene,
  ShaderMaterial,
  SpotLight,
  Vector3,
} from "three";
import { Reflector } from "three/examples/jsm/objects/Reflector.js";
import type { Material } from "three";
import { ARM_REST } from "./body";
import { ease, lerp, smooth } from "./scene-math";
import {
  fitDistance,
  type LandingScene,
  type SceneKit,
  type SceneTheme,
} from "./stage";
import {
  DRESS_LAGS,
  createCourse,
  createTimeline,
  createWalker,
  handOnHip,
} from "./walk";

const FOV = 30;
const RUNWAY_W = 3.2;
const END = { x: 0, z: 0.1 };
const SCENE_SECONDS = 15;

const UP = new Vector3(0, 1, 0);
const ONE = new Vector3(1, 1, 1);

function curtain(
  width: number,
  height: number,
  folds: number,
  seg: number,
  depth: number,
) {
  const geometry = new PlaneGeometry(width, height, seg, 1);
  const position = geometry.getAttribute("position");
  for (let i = 0; i < position.count; i++) {
    const x = position.getX(i);
    position.setZ(
      i,
      depth *
        (Math.sin((x / width) * folds * Math.PI * 2) +
          0.35 * Math.sin((x / width) * folds * 5.3 + 1.7)),
    );
  }
  geometry.computeVertexNormals();
  return geometry;
}

export function createRunwayScene(kit: SceneKit): LandingScene {
  const { body, garment, walk } = kit;
  const scene = new Scene();
  scene.environment = kit.env;
  scene.environmentIntensity = 0.6;
  const camera = new PerspectiveCamera(FOV, 1, 0.1, 80);
  const background = new Color();
  scene.background = background;
  scene.fog = new Fog(background, 10, 26);

  const walker = createWalker(body, walk);
  const timeline = createTimeline(walk, SCENE_SECONDS, 1.7, 2.6);
  const course = createCourse(walk.speed * timeline.end, 0.8, END);
  const hip = handOnHip();
  const standQ = Object.fromEntries(
    walk.bones.map((n) => [n, new Quaternion(...walk.stand.q[n])]),
  );

  const materials: Material[] = [];
  const geometries: { dispose(): void }[] = [];
  const track = <T extends Material>(m: T) => {
    materials.push(m);
    return m;
  };
  const set = new Group();
  scene.add(set);
  const add = (geometry: BoxGeometry | PlaneGeometry, material: Material) => {
    geometries.push(geometry);
    const mesh = new Mesh(geometry, material);
    set.add(mesh);
    return mesh;
  };

  const floorMat = track(
    new MeshPhysicalMaterial({
      roughness: 0.14,
      metalness: 0,
      clearcoat: 1,
      clearcoatRoughness: 0.06,
      envMapIntensity: 0.9,
      transparent: !kit.lite,
      opacity: kit.lite ? 1 : 0.86,
    }),
  );
  const sideMat = track(new MeshStandardMaterial({ roughness: 0.9 }));
  const curtainMat = track(
    new MeshPhysicalMaterial({
      roughness: 0.82,
      side: DoubleSide,
      sheen: 1,
      sheenRoughness: 0.6,
      sheenColor: new Color(1, 0.86, 0.9),
    }),
  );
  const voidMat = track(new MeshBasicMaterial({ color: 0x07060a, fog: false }));

  const length = 17;
  const runway = add(new BoxGeometry(RUNWAY_W, 0.1, length), floorMat);
  runway.position.set(0, -0.05, -length / 2 + 4.8);
  runway.receiveShadow = true;
  // The dark floor either side, where the audience sits.
  const ground = add(new PlaneGeometry(60, 60), sideMat);
  ground.rotation.x = -Math.PI / 2;
  ground.position.y = -0.101;

  let mirror: Reflector | null = null;
  if (!kit.lite) {
    mirror = new Reflector(new PlaneGeometry(RUNWAY_W, length), {
      textureWidth: 640,
      textureHeight: 640,
      clipBias: 0.003,
      color: 0xb8aab0,
    });
    mirror.rotation.x = -Math.PI / 2;
    mirror.position.set(0, -0.002, -length / 2 + 4.8);
    set.add(mirror);
    geometries.push(mirror.geometry);
  }

  // Draped curtains down both sides, with the black gap at the far end.
  const wallX = RUNWAY_W / 2 + 2.3;
  for (const sign of [-1, 1]) {
    const side = add(curtain(length + 4, 6.4, 22, 220, 0.2), curtainMat);
    side.rotation.y = (-sign * Math.PI) / 2;
    side.position.set(sign * wallX, 3.1, -length / 2 + 4.8);
  }
  const backZ = 4.8 - length - 0.2;
  for (const sign of [-1, 1]) {
    const panel = add(curtain(wallX - 0.9, 6.4, 8, 90, 0.2), curtainMat);
    panel.position.set(sign * (0.9 + (wallX - 0.9) / 2), 3.1, backZ);
  }
  const gap = add(new PlaneGeometry(1.8, 6.4), voidMat);
  gap.position.set(0, 3.1, backZ - 0.05);

  scene.add(new AmbientLight(0xffffff, 0.12));
  const key = new DirectionalLight(0xfff0e4, 2.4);
  key.position.set(1.6, 5.6, 3.4);
  key.target.position.set(0, 0.8, -1.8);
  key.castShadow = true;
  const shadowSize = kit.lite ? 1024 : 2048;
  key.shadow.mapSize.set(shadowSize, shadowSize);
  key.shadow.radius = 5;
  key.shadow.bias = -0.0004;
  key.shadow.normalBias = 0.015;
  Object.assign(key.shadow.camera, {
    left: -3.2,
    right: 3.2,
    top: 4.6,
    bottom: -4.6,
    near: 0.5,
    far: 16,
  });
  scene.add(key, key.target);
  // A cool rim from behind the runway end and pink uplights on the curtains.
  const rim = new DirectionalLight(0xdfe8ff, 1.0);
  rim.position.set(-1.8, 3.8, -6);
  rim.target.position.set(0, 0.9, -1.5);
  scene.add(rim, rim.target);
  const uplights: PointLight[] = [];
  for (const sign of [-1, 1]) {
    for (let i = 0; i < 4; i++) {
      const light = new PointLight(0xff9fb6, 6, 9, 1.6);
      light.position.set(sign * (wallX - 0.7), 0.4, 3 - i * 3.6);
      scene.add(light);
      uplights.push(light);
    }
  }
  const spot = new SpotLight(0xfff5ec, 40, 18, 0.5, 0.7, 1.4);
  spot.position.set(0, 6.5, 1.5);
  spot.target.position.set(0, 0, -1.5);
  scene.add(spot, spot.target);

  const walkerGroup = new Group();
  scene.add(walkerGroup);
  let attached = false;

  const hipsWorld = new Matrix4();
  const place = (t: number, out: Matrix4) => {
    const gait = timeline.gait(Math.max(0, t));
    const c = course.at(walk.speed * gait);
    walker.pose(gait);
    const b = body.bones.hips;
    out
      .compose(
        new Vector3(c.x, 0, c.z),
        new Quaternion().setFromAxisAngle(UP, c.heading),
        ONE,
      )
      .multiply(new Matrix4().compose(b.position, b.quaternion, ONE));
    return c;
  };

  const upperRest = new Vector3(
    -ARM_REST.upper.x,
    ARM_REST.upper.y,
    ARM_REST.upper.z,
  );
  const foreRest = new Vector3(
    -ARM_REST.fore.x,
    ARM_REST.fore.y,
    ARM_REST.fore.z,
  );
  const swing = (from: Vector3, to: Vector3) =>
    new Quaternion().setFromUnitVectors(
      from.clone().normalize(),
      to.clone().normalize(),
    );

  return {
    scene,
    camera,
    activate() {
      body.reset();
      body.clip.constant = 100;
      walkerGroup.add(body.root);
      body.root.add(garment.pivot);
      garment.setFabric(1);
      garment.setVariant(0, 0, 0);
      attached = true;
    },
    update(p: number, aspect: number, theme: SceneTheme) {
      if (!attached) return;
      camera.aspect = aspect;
      const dark = theme.mode === "dark";
      background.set(dark ? 0x0d0a10 : 0x2a2025);
      (scene.fog as Fog).color.copy(background);
      curtainMat.color.set(dark ? 0xc98c9c : 0xf1c4d0);
      floorMat.color.set(dark ? 0xcfc8cc : 0xf6f2f4);
      sideMat.color.set(dark ? 0x0b0a0d : 0x2b2327);
      scene.environmentIntensity = dark ? 0.35 : 0.6;
      key.intensity = dark ? 2.0 : 2.4;
      uplights.forEach((l) => (l.intensity = dark ? 4 : 6));
      spot.intensity = dark ? 34 : 40;
      if (mirror) {
        const u = (mirror.material as ShaderMaterial).uniforms as {
          color: { value: Color };
        };
        u.color.value.set(dark ? 0x7a7078 : 0xb8aab0);
      }

      const t = p * timeline.duration;
      // Where the hips were a moment ago, for the dress.
      const lagged = DRESS_LAGS.map((lag) => {
        const m = new Matrix4();
        place(t - lag, m);
        return m;
      }) as [Matrix4, Matrix4];
      const now = place(t, hipsWorld);
      const inverse = hipsWorld.clone().invert();
      const lags = lagged.map((m) => inverse.clone().multiply(m)) as [
        Matrix4,
        Matrix4,
      ];

      walkerGroup.position.set(now.x, 0, now.z);
      walkerGroup.rotation.y = now.heading;

      // The last beat settles into the pose, hand on hip.
      const w = smooth(timeline.hold(t));
      if (w > 0.001) {
        const bones = body.bones;
        // She settles out of the stride into a stand.
        const settle = smooth(timeline.hold(t) * 1.15 - 0.15);
        for (const name of walk.bones) {
          const bone = bones[name as keyof typeof bones];
          bone.quaternion.slerp(standQ[name], settle);
        }
        bones.hips.position.y = lerp(
          bones.hips.position.y,
          walk.stand.hips[1],
          settle,
        );
        bones.hips.position.x = lerp(bones.hips.position.x, 0, settle);
        bones.hips.position.z = lerp(bones.hips.position.z, 0, settle);
        const armQ = swing(upperRest, hip.upper);
        const foreQ = swing(
          foreRest,
          hip.fore.clone().applyQuaternion(armQ.clone().invert()),
        );
        bones.armR.quaternion.slerp(armQ, w);
        bones.forearmR.quaternion.slerp(foreQ, w);
        bones.hips.position.y -= 0.012 * w;
      }
      const b = body.bones;
      const leg = (thigh: Quaternion, shin: Quaternion, x: number) => {
        const hip = new Vector3(x, 0, 0);
        const knee = hip
          .clone()
          .add(new Vector3(0, -0.4, 0).applyQuaternion(thigh));
        const ankle = knee
          .clone()
          .add(
            new Vector3(0, -0.395, 0).applyQuaternion(
              thigh.clone().multiply(shin),
            ),
          );
        return { hip, knee, ankle };
      };
      const legs = [
        leg(b.thighL.quaternion, b.shinL.quaternion, 0.085),
        leg(b.thighR.quaternion, b.shinR.quaternion, -0.085),
      ];
      garment.pivot.position.copy(b.hips.position);
      garment.pivot.quaternion.copy(b.hips.quaternion);
      garment.drive({ lags, legs, time: t });

      // The camera waits at the end of the runway; she walks into frame and fills it.
      const settle = ease(p, 0.62, 0.9);
      const dist = fitDistance(FOV, aspect, 0.9, 1.1);
      camera.position.set(
        0,
        lerp(1.3, 1.1, settle),
        END.z + Math.max(3.4, dist) + 0.35,
      );
      camera.lookAt(0, lerp(0.95, 0.9, settle), -1.4);
      camera.updateProjectionMatrix();
    },
    dispose() {
      materials.forEach((m) => m.dispose());
      geometries.forEach((g) => g.dispose());
      mirror?.dispose();
      key.shadow.map?.dispose();
    },
  };
}
