// Scene 3, a runway walk: a three.js runway venue (curtains, glossy floor,
// edge lights) with a real model walking in it. The model is a cut-out of a
// real video, drawn as a video-textured billboard that stands on the floor and
// walks toward the camera; scroll scrubs the video forward and back. Her
// reflection and contact shadow are drawn in the venue, and the venue's pink
// light tints her.
import {
  AmbientLight,
  BoxGeometry,
  CanvasTexture,
  Color,
  DirectionalLight,
  DoubleSide,
  Fog,
  Group,
  LinearFilter,
  Mesh,
  MeshBasicMaterial,
  MeshPhysicalMaterial,
  MeshStandardMaterial,
  PerspectiveCamera,
  PlaneGeometry,
  PointLight,
  Scene,
  ShaderMaterial,
  SRGBColorSpace,
  SpotLight,
  VideoTexture,
} from "three";
import { Reflector } from "three/examples/jsm/objects/Reflector.js";
import type { Material } from "three";
import { clamp01, lerp } from "./scene-math";
import type { LandingScene, SceneKit, SceneTheme } from "./stage";
import { WALKER } from "./walkerTrack";

const FOV = 30;
const RUNWAY_W = 3.2;
const LENGTH = 17;
const RUNWAY_Z0 = 4.8;
const CAMERA = { x: 0, y: 1.05, z: 4.4 };
const HUMAN_H = 1.78;
const STILL = 0.8;
const CLIP = {
  webm: "/landing/runway/walker.webm",
  mov: "/landing/runway/walker.mov",
  seconds: (WALKER.frames - 1) / WALKER.fps,
};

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

// Soft radial falloff used for the contact shadow and the stage glow.
function radialTexture(inner: string, outer: string) {
  const size = 128;
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (ctx) {
    const gradient = ctx.createRadialGradient(
      size / 2,
      size / 2,
      0,
      size / 2,
      size / 2,
      size / 2,
    );
    gradient.addColorStop(0, inner);
    gradient.addColorStop(1, outer);
    ctx.fillStyle = gradient;
    ctx.fillRect(0, 0, size, size);
  }
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  return texture;
}

const track = (name: "cx" | "head" | "hem", frame: number) => {
  const values = WALKER[name];
  const i = Math.min(WALKER.frames - 2, Math.max(0, Math.floor(frame)));
  return lerp(values[i], values[i + 1], Math.min(1, Math.max(0, frame - i)));
};

// The cut-out video, loaded the first time the scene is shown.
function createClip(onFrame: () => void) {
  const video = document.createElement("video");
  video.muted = true;
  video.playsInline = true;
  video.preload = "auto";
  video.crossOrigin = "anonymous";
  video.setAttribute("aria-hidden", "true");
  const safari = /^((?!chrome|android).)*safari/i.test(navigator.userAgent);
  video.src = safari ? CLIP.mov : CLIP.webm;
  // A browser that claims Safari but cannot play the HEVC file falls back to the webm.
  video.addEventListener("error", () => {
    if (video.src.endsWith(".mov")) {
      video.src = CLIP.webm;
      video.load();
    }
  });
  const texture = new VideoTexture(video);
  texture.colorSpace = SRGBColorSpace;
  texture.minFilter = LinearFilter;
  texture.magFilter = LinearFilter;
  texture.generateMipmaps = false;
  const refresh = () => {
    texture.needsUpdate = true;
    onFrame();
  };
  video.addEventListener("loadeddata", refresh);
  video.addEventListener("seeked", refresh);
  video.load();
  return {
    video,
    texture,
    get ready() {
      return video.readyState >= 2;
    },
    seek(seconds: number) {
      if (Math.abs(video.currentTime - seconds) > 0.01)
        video.currentTime = seconds;
    },
    dispose() {
      video.removeEventListener("loadeddata", refresh);
      video.removeEventListener("seeked", refresh);
      video.removeAttribute("src");
      video.load();
      texture.dispose();
    },
  };
}

export function createRunwayScene(kit: SceneKit): LandingScene {
  const scene = new Scene();
  scene.environment = kit.env;
  scene.environmentIntensity = 0.6;
  const camera = new PerspectiveCamera(FOV, 1, 0.1, 80);
  const background = new Color();
  scene.background = background;
  scene.fog = new Fog(background, 12, 28);

  const materials: Material[] = [];
  const geometries: { dispose(): void }[] = [];
  const textures: { dispose(): void }[] = [];
  const track$ = <T extends Material>(m: T) => {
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

  const floorMat = track$(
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
  const sideMat = track$(new MeshStandardMaterial({ roughness: 0.9 }));
  const curtainMat = track$(
    new MeshPhysicalMaterial({
      roughness: 0.82,
      side: DoubleSide,
      sheen: 1,
      sheenRoughness: 0.6,
      sheenColor: new Color(1, 0.86, 0.9),
    }),
  );
  const stripMat = track$(
    new MeshBasicMaterial({ color: 0xfff1f4, fog: false }),
  );

  const runwayZ = RUNWAY_Z0 - LENGTH / 2;
  const runway = add(new BoxGeometry(RUNWAY_W, 0.1, LENGTH), floorMat);
  runway.position.set(0, -0.05, runwayZ);
  runway.receiveShadow = true;
  // The dark floor either side, where the audience sits.
  const ground = add(new PlaneGeometry(60, 60), sideMat);
  ground.rotation.x = -Math.PI / 2;
  ground.position.y = -0.101;
  // Lights set into the runway edge.
  for (const sign of [-1, 1]) {
    const strip = add(new BoxGeometry(0.035, 0.012, LENGTH), stripMat);
    strip.position.set(sign * (RUNWAY_W / 2 - 0.05), 0.004, runwayZ);
  }

  let mirror: Reflector | null = null;
  if (!kit.lite) {
    mirror = new Reflector(new PlaneGeometry(RUNWAY_W, LENGTH), {
      textureWidth: 768,
      textureHeight: 768,
      clipBias: 0.003,
      color: 0xb8aab0,
    });
    mirror.rotation.x = -Math.PI / 2;
    mirror.position.set(0, -0.002, runwayZ);
    set.add(mirror);
    geometries.push(mirror.geometry);
  }

  // Draped curtains down both sides and across the far end.
  const wallX = RUNWAY_W / 2 + 2.3;
  const backZ = RUNWAY_Z0 - LENGTH - 0.2;
  for (const sign of [-1, 1]) {
    const side = add(curtain(LENGTH + 4, 6.4, 22, 220, 0.2), curtainMat);
    side.rotation.y = (-sign * Math.PI) / 2;
    side.position.set(sign * wallX, 3.1, runwayZ);
  }
  const back = add(curtain(wallX * 2 + 0.4, 6.4, 20, 200, 0.2), curtainMat);
  back.position.set(0, 3.1, backZ);
  // A warm glow where the models enter, in front of the far curtain.
  const glowTexture = radialTexture(
    "rgba(255,236,232,1)",
    "rgba(255,236,232,0)",
  );
  textures.push(glowTexture);
  const glowMat = track$(
    new MeshBasicMaterial({
      map: glowTexture,
      transparent: true,
      opacity: 0.85,
      depthWrite: false,
      fog: false,
    }),
  );
  const glow = add(new PlaneGeometry(7.5, 5), glowMat);
  glow.position.set(0, 1.9, backZ + 0.45);

  scene.add(new AmbientLight(0xffffff, 0.12));
  const key = new DirectionalLight(0xfff0e4, 2.2);
  key.position.set(1.6, 5.6, 3.4);
  key.target.position.set(0, 0.8, -1.8);
  scene.add(key, key.target);
  const rim = new DirectionalLight(0xdfe8ff, 0.8);
  rim.position.set(-1.8, 3.8, -6);
  rim.target.position.set(0, 0.9, -1.5);
  scene.add(rim, rim.target);
  const uplights: PointLight[] = [];
  for (const sign of [-1, 1]) {
    for (let i = 0; i < 5; i++) {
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

  // The walker: a billboard that stands where her hem meets the floor.
  const tint = { value: new Color(1, 1, 1) };
  const makeWalkerMaterial = (reflection: boolean) => {
    const material = new MeshBasicMaterial({
      transparent: true,
      depthWrite: false,
    });
    material.onBeforeCompile = (shader) => {
      shader.uniforms.uTint = tint;
      shader.fragmentShader = shader.fragmentShader
        .replace("void main() {", "uniform vec3 uTint;\nvoid main() {")
        .replace(
          "#include <map_fragment>",
          `#include <map_fragment>
          diffuseColor.rgb *= uTint;
          diffuseColor.a *= smoothstep(0.0, 0.03, vMapUv.y);
          ${
            reflection
              ? "diffuseColor.a *= 0.3 * (1.0 - smoothstep(0.06, 0.5, vMapUv.y));"
              : ""
          }`,
        );
    };
    material.customProgramCacheKey = () =>
      reflection ? "walker-echo" : "walker";
    materials.push(material);
    return material;
  };
  const walkerMat = makeWalkerMaterial(false);
  const plane = new PlaneGeometry(1, 1);
  geometries.push(plane);
  const walker = new Mesh(plane, walkerMat);
  walker.renderOrder = 2;
  walker.visible = false;
  scene.add(walker);

  // Her reflection when the floor has no mirror pass (phones).
  const echoMat = kit.lite ? makeWalkerMaterial(true) : null;
  const echo = echoMat ? new Mesh(plane, echoMat) : null;
  if (echo) {
    echo.renderOrder = 1;
    echo.visible = false;
    scene.add(echo);
  }

  // The contact shadow under her and under the train.
  const shadowTexture = radialTexture("rgba(0,0,0,0.9)", "rgba(0,0,0,0)");
  textures.push(shadowTexture);
  const shadowMat = new MeshBasicMaterial({
    map: shadowTexture,
    transparent: true,
    opacity: 0.38,
    depthWrite: false,
    color: 0x000000,
  });
  materials.push(shadowMat);
  const shadowGeo = new PlaneGeometry(1, 1);
  geometries.push(shadowGeo);
  const shadow = new Mesh(shadowGeo, shadowMat);
  shadow.rotation.x = -Math.PI / 2;
  shadow.renderOrder = 0;
  scene.add(shadow);

  let clip: ReturnType<typeof createClip> | null = null;
  const place = (seconds: number, p: number, aspect: number) => {
    const frame = seconds * WALKER.fps;
    const cx = track("cx", frame);
    const head = track("head", frame);
    const hem = track("hem", frame);
    const { cropTop, width, height } = WALKER.frame;
    // Metres per source pixel: she keeps her real height whatever the clip's zoom.
    const s = HUMAN_H / (hem - head);
    const quadW = width * s;
    const quadH = (height - cropTop) * s;

    // Camera distance at the end fits her and her train; she starts twice as far.
    const tan = Math.tan((FOV * Math.PI) / 360);
    const fitH = HUMAN_H / (0.8 * 2 * tan);
    const last = WALKER.frames - 1;
    const endWidth = (width * HUMAN_H) / (WALKER.hem[last] - WALKER.head[last]);
    const fitW = (0.9 * endWidth) / (0.96 * aspect * 2 * tan);
    const near = Math.max(fitH, fitW);
    const z = CAMERA.z - lerp(near * 2.1, near, p);

    walker.scale.set(quadW, quadH, 1);
    // Her torso stays on the runway's centre line; the clip's sideways drift is dropped.
    walker.position.set(
      (width / 2 - cx) * s,
      (hem - (cropTop + height) / 2) * s,
      z,
    );
    if (echo) {
      echo.scale.set(quadW, -quadH, 1);
      echo.position.set(
        (width / 2 - cx) * s,
        -(hem - (cropTop + height) / 2) * s,
        z,
      );
    }
    shadow.position.set(0, 0.004, z - 0.05);
    shadow.scale.set(quadW * 0.85, 0.55 * (quadW / 1.1), 1);
  };

  return {
    scene,
    camera,
    activate() {
      if (clip) return;
      clip = createClip(() => {
        if (!walkerMat.map && clip) {
          walkerMat.map = clip.texture;
          walkerMat.needsUpdate = true;
          if (echoMat) {
            echoMat.map = clip.texture;
            echoMat.needsUpdate = true;
          }
        }
        kit.invalidate();
      });
    },
    update(progress: number, aspect: number, theme: SceneTheme) {
      // Reduce Motion shows one still: mid-stride, before the skirt edge frays.
      const p = matchMedia("(prefers-reduced-motion: reduce)").matches
        ? STILL
        : progress;
      camera.aspect = aspect;
      const dark = theme.mode === "dark";
      background.set(dark ? 0x0d0a10 : 0x2a2025);
      (scene.fog as Fog).color.copy(background);
      curtainMat.color.set(dark ? 0xc98c9c : 0xf1c4d0);
      floorMat.color.set(dark ? 0xcfc8cc : 0xf6f2f4);
      sideMat.color.set(dark ? 0x0b0a0d : 0x2b2327);
      glowMat.opacity = dark ? 0.55 : 0.85;
      stripMat.color.set(dark ? 0xd9a7b6 : 0xfff1f4);
      scene.environmentIntensity = dark ? 0.35 : 0.6;
      key.intensity = dark ? 1.8 : 2.2;
      uplights.forEach((l) => (l.intensity = dark ? 4 : 6));
      spot.intensity = dark ? 34 : 40;
      if (mirror) {
        const u = (mirror.material as ShaderMaterial).uniforms as {
          color: { value: Color };
        };
        u.color.value.set(dark ? 0x7a7078 : 0xb8aab0);
      }
      // The venue's pink light on her: a touch of warmth, dimmer at night.
      tint.value.set(dark ? 0xd8cfd3 : 0xfff3f2);
      shadowMat.opacity = dark ? 0.5 : 0.38;

      const seconds = clamp01(p) * CLIP.seconds;
      if (clip) clip.seek(seconds);
      const ready = (clip?.ready ?? false) && walkerMat.map !== null;
      walker.visible = ready;
      shadow.visible = ready;
      if (echo) echo.visible = ready;
      if (ready) place(seconds, clamp01(p), aspect);

      camera.position.set(CAMERA.x, CAMERA.y, CAMERA.z);
      camera.lookAt(0, 0.95, -3);
      camera.updateProjectionMatrix();
    },
    dispose() {
      clip?.dispose();
      materials.forEach((m) => m.dispose());
      geometries.forEach((g) => g.dispose());
      textures.forEach((t) => t.dispose());
      mirror?.dispose();
    },
  };
}
