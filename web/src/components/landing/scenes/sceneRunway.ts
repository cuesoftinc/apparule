// Scene 3, a runway walk: a rendered runway venue (a Blender plate drawn as the
// backdrop) with a real model walking down it. The model is a cut-out of a real
// video, drawn as a video-textured billboard that stands on the runway at the
// distance the plate's own camera gives, so her feet follow the lacquer's
// perspective. She is graded to the venue's light, with a rim from the lamps
// behind her, a contact shadow and a soft upside-down reflection in the
// lacquer, all drawn from her own cut-out; scroll scrubs the clip and walks her
// towards the camera, one clip frame per step so she never glides, and her key
// rises and falls as she walks through the spots' pools.
import {
  CanvasTexture,
  Color,
  DoubleSide,
  LinearFilter,
  Mesh,
  MeshBasicMaterial,
  PerspectiveCamera,
  PlaneGeometry,
  Scene,
  ShaderMaterial,
  SRGBColorSpace,
  Texture,
  TextureLoader,
  Vector2,
  Vector3,
} from "three";
import type { Material } from "three";
import { clamp01, lerp } from "./scene-math";
import type { LandingScene, SceneKit, SceneTheme } from "./stage";
import { createRunwayClip, type RunwayClip } from "./runwayClip";
import { WALKER } from "./walkerTrack";
import {
  GRADE,
  placeVenueCamera,
  plateCover,
  STILL_PROGRESS,
  VENUE,
  walkerDistance,
  walkerFrame,
  walkerKey,
} from "./venue";

const STILL_SECONDS = VENUE.stillFrame / WALKER.fps;
// Her distance at the start and at the end of the walk, for the haze that fades her far away.
const FAR = walkerDistance(0);
const NEAR = walkerDistance(1);

// Soft radial falloff used for the contact shadow.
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
    gradient.addColorStop(0.45, inner.replace(/[\d.]+\)$/, "0.45)"));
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

// Her upside-down reflection: blurred more the further it falls from her feet,
// and faded out, as a lacquered floor shows a figure.
const ECHO_VERTEX = `
varying vec2 vUv;
void main() {
  vUv = uv;
  gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
}`;
const ECHO_FRAGMENT = `
uniform sampler2D map;
uniform float uStrength;
uniform float uFloorV;
uniform vec2 uQuad;
uniform vec3 uTint;
varying vec2 vUv;
const vec2 TAPS[12] = vec2[12](
  vec2(-0.326, -0.406), vec2(-0.840, -0.074), vec2(-0.696, 0.457),
  vec2(-0.203, 0.621), vec2(0.962, -0.195), vec2(0.473, -0.480),
  vec2(0.519, 0.767), vec2(0.185, -0.893), vec2(0.507, 0.064),
  vec2(0.896, 0.412), vec2(-0.322, -0.933), vec2(-0.792, -0.598));
void main() {
  float below = vUv.y - uFloorV;
  float dist = max(below, 0.0) * uQuad.y;
  float radius = 0.012 + 0.11 * dist;
  vec2 spread = vec2(radius / uQuad.x, radius / uQuad.y);
  vec4 acc = vec4(0.0);
  for (int i = 0; i < 12; i++) {
    vec4 s = texture2D(map, vUv + TAPS[i] * spread);
    acc += vec4(s.rgb * s.a, s.a);
  }
  acc /= 12.0;
  float fade = uStrength * exp(-dist * 1.9) * smoothstep(0.0, 0.01, below);
  gl_FragColor = vec4(acc.rgb / max(acc.a, 0.001) * uTint, acc.a * fade);
  #include <colorspace_fragment>
}`;

export function createRunwayScene(kit: SceneKit): LandingScene {
  const scene = new Scene();
  const camera = new PerspectiveCamera(VENUE.fov, 1, 0.1, 80);
  // Shown for the moment before a plate has loaded, so the canvas is never empty.
  const fallback = new Color();
  scene.background = fallback;

  const materials: Material[] = [];
  const geometries: { dispose(): void }[] = [];
  const textures: { dispose(): void }[] = [];

  // The plate: one full-frame quad per theme, drawn behind everything.
  const plateGeo = new PlaneGeometry(2, 2);
  geometries.push(plateGeo);
  type Mode = "light" | "dark";
  const plates = {} as Record<
    Mode,
    { mesh: Mesh; mat: MeshBasicMaterial; texture: Texture | null }
  >;
  for (const mode of ["light", "dark"] as const) {
    const mat = new MeshBasicMaterial({
      depthTest: false,
      depthWrite: false,
      toneMapped: false,
      fog: false,
    });
    mat.onBeforeCompile = (shader) => {
      shader.vertexShader = shader.vertexShader.replace(
        "#include <project_vertex>",
        "gl_Position = vec4(position.xy, 1.0, 1.0);",
      );
    };
    materials.push(mat);
    const mesh = new Mesh(plateGeo, mat);
    mesh.frustumCulled = false;
    mesh.renderOrder = -10;
    mesh.visible = false;
    scene.add(mesh);
    plates[mode] = { mesh, mat, texture: null };
  }
  const loader = new TextureLoader();
  const loadPlate = (mode: Mode) => {
    const entry = plates[mode];
    if (entry.texture) return;
    entry.texture = new Texture();
    loader.load(VENUE.plates[mode], (texture) => {
      texture.colorSpace = SRGBColorSpace;
      texture.minFilter = LinearFilter;
      texture.generateMipmaps = false;
      entry.texture?.dispose();
      entry.texture = texture;
      entry.mat.map = texture;
      entry.mat.needsUpdate = true;
      kit.invalidate();
    });
  };

  // The walker: a billboard that stands where her hem meets the runway, graded to the venue.
  const grade = {
    tint: { value: new Vector3(1, 1, 1) },
    lift: { value: new Vector3() },
    rim: { value: new Vector3() },
    rimK: { value: 0 },
    haze: { value: new Vector3() },
    hazeK: { value: 0 },
    sat: { value: 1 },
    gain: { value: 1 },
    keyTop: { value: 0 },
    keyFall: { value: 0 },
    floorV: { value: 0 },
    texel: { value: new Vector2(1 / 556, 1 / 900) },
  };
  const walkerMat = new MeshBasicMaterial({
    transparent: true,
    depthWrite: false,
    toneMapped: false,
  });
  walkerMat.onBeforeCompile = (shader) => {
    Object.assign(shader.uniforms, {
      uTint: grade.tint,
      uLift: grade.lift,
      uRim: grade.rim,
      uRimK: grade.rimK,
      uHaze: grade.haze,
      uHazeK: grade.hazeK,
      uSat: grade.sat,
      uGain: grade.gain,
      uKeyTop: grade.keyTop,
      uKeyFall: grade.keyFall,
      uFloorV: grade.floorV,
      uTexel: grade.texel,
    });
    shader.fragmentShader = shader.fragmentShader
      .replace(
        "void main() {",
        `uniform vec3 uTint;
uniform vec3 uLift;
uniform vec3 uRim;
uniform float uRimK;
uniform vec3 uHaze;
uniform float uHazeK;
uniform float uSat;
uniform float uGain;
uniform float uKeyTop;
uniform float uKeyFall;
uniform float uFloorV;
uniform vec2 uTexel;
void main() {`,
      )
      .replace(
        "#include <map_fragment>",
        `#include <map_fragment>
        {
          vec2 reach = uTexel * 3.0;
          float aL = texture2D(map, vMapUv - vec2(reach.x, 0.0)).a;
          float aR = texture2D(map, vMapUv + vec2(reach.x, 0.0)).a;
          float aU = texture2D(map, vMapUv + vec2(0.0, reach.y)).a;
          float solid = smoothstep(0.85, 1.0, diffuseColor.a);
          float top = solid * (1.0 - aU);
          float side = solid * (1.0 - min(aL, aR));
          float edge = top + 0.35 * side;
          float aboveFloor = smoothstep(uFloorV + 0.05, uFloorV + 0.6, vMapUv.y);
          // The matte's soft edge keeps a pale fringe of the old backdrop: take the colour of the
          // darkest solid pixel just inside it.
          vec3 c = diffuseColor.rgb;
          vec2 near = uTexel * 3.0;
          vec4 taps[4] = vec4[4](
            texture2D(map, vMapUv + vec2(near.x, 0.0)),
            texture2D(map, vMapUv - vec2(near.x, 0.0)),
            texture2D(map, vMapUv + vec2(0.0, near.y)),
            texture2D(map, vMapUv - vec2(0.0, near.y)));
          vec3 inner = c;
          float innerLum = 9.0;
          for (int i = 0; i < 4; i++) {
            float tl = dot(taps[i].rgb, vec3(0.2126, 0.7152, 0.0722));
            if (taps[i].a > 0.9 && tl < innerLum) {
              innerLum = tl;
              inner = taps[i].rgb;
            }
          }
          c = mix(c, inner, 0.9 * (1.0 - smoothstep(0.5, 0.98, diffuseColor.a)));
          float lum = dot(c, vec3(0.2126, 0.7152, 0.0722));
          c = mix(vec3(lum), c, uSat) * uTint;
          c *= uGain * mix(1.0 - uKeyFall, 1.0 + uKeyTop, smoothstep(uFloorV, 0.9, vMapUv.y));
          c = uLift + c * (1.0 - uLift);
          c += (c * 0.9 + 0.012) * uRim * edge * aboveFloor * uRimK;
          c = mix(c, uHaze, uHazeK);
          diffuseColor.rgb = c;
        }
        diffuseColor.a *= smoothstep(0.0, 0.03, vMapUv.y);`,
      );
  };
  walkerMat.customProgramCacheKey = () => "walker-graded";
  materials.push(walkerMat);
  const plane = new PlaneGeometry(1, 1);
  geometries.push(plane);
  const walker = new Mesh(plane, walkerMat);
  walker.renderOrder = 2;
  walker.visible = false;
  scene.add(walker);

  // Her reflection in the lacquer.
  const echoUniforms = {
    map: { value: null as Texture | null },
    uStrength: { value: 0.3 },
    uFloorV: grade.floorV,
    uQuad: { value: new Vector2(1, 1) },
    uTint: { value: new Vector3(0.92, 0.88, 0.88) },
  };
  const echoMat = new ShaderMaterial({
    uniforms: echoUniforms,
    vertexShader: ECHO_VERTEX,
    fragmentShader: ECHO_FRAGMENT,
    transparent: true,
    depthWrite: false,
    side: DoubleSide,
  });
  materials.push(echoMat);
  const echo = new Mesh(plane, echoMat);
  echo.renderOrder = 1;
  echo.visible = false;
  scene.add(echo);

  // Her contact shadow: a tight one under her feet and a wide soft one round the train.
  const shadowTexture = radialTexture("rgba(0,0,0,0.9)", "rgba(0,0,0,0)");
  textures.push(shadowTexture);
  const shadowMat = new MeshBasicMaterial({
    map: shadowTexture,
    transparent: true,
    opacity: 0.55,
    depthWrite: false,
    toneMapped: false,
    color: 0x000000,
  });
  materials.push(shadowMat);
  const shadowGeo = new PlaneGeometry(1, 1);
  geometries.push(shadowGeo);
  const contact = new Mesh(shadowGeo, shadowMat);
  const penumbra = new Mesh(shadowGeo, shadowMat);
  for (const shadow of [contact, penumbra]) {
    shadow.rotation.x = -Math.PI / 2;
    shadow.renderOrder = 0;
    shadow.visible = false;
    scene.add(shadow);
  }

  let clip: RunwayClip | null = null;
  const place = (seconds: number, p: number) => {
    const frame = seconds * WALKER.fps;
    const cx = track("cx", frame);
    const head = track("head", frame);
    const hem = track("hem", frame);
    const { cropTop, width, height } = WALKER.frame;
    // Metres per source pixel: she keeps her real height whatever the clip's zoom.
    const s = VENUE.humanHeight / (hem - head);
    const quadW = width * s;
    const quadH = (height - cropTop) * s;
    const z = -walkerDistance(p);

    // Her torso stays on the runway's centre line; the clip's sideways drift is dropped.
    const x = (width / 2 - cx) * s;
    const y = (hem - (cropTop + height) / 2) * s;
    walker.scale.set(quadW, quadH, 1);
    walker.position.set(x, y, z);
    echo.scale.set(quadW, -quadH, 1);
    echo.position.set(x, -y, z);
    echoUniforms.uQuad.value.set(quadW, quadH);
    grade.floorV.value = (height - hem) / (height - cropTop);

    // Her train trails behind her, so the soft shadow sits a little further back.
    contact.position.set(0, 0.003, z - 0.03);
    contact.scale.set(0.8, 0.34, 1);
    penumbra.position.set(0, 0.002, z - 0.3);
    penumbra.scale.set(Math.min(quadW, 2.2), 1.1, 1);
  };

  return {
    scene,
    camera,
    activate() {
      if (clip) return;
      clip = createRunwayClip(() => {
        if (!walkerMat.map && clip) {
          walkerMat.map = clip.texture;
          walkerMat.needsUpdate = true;
          echoUniforms.map.value = clip.texture;
        }
        kit.invalidate();
      });
    },
    update(progress: number, aspect: number, theme: SceneTheme) {
      // Reduce Motion shows one still, mid-stride; the still frame also stands for her
      // where no clip has alpha, and she is frozen where it was taken.
      const p =
        matchMedia("(prefers-reduced-motion: reduce)").matches || clip?.still
          ? STILL_PROGRESS
          : progress;
      const mode: Mode = theme.mode === "dark" ? "dark" : "light";
      const look = GRADE[mode];
      fallback.set(mode === "dark" ? 0x121010 : 0x4a423c);
      loadPlate(mode);
      for (const key of ["light", "dark"] as const) {
        const entry = plates[key];
        entry.mesh.visible = key === mode && entry.mat.map !== null;
      }
      const shown = plates[mode].texture;
      if (shown && shown.image) {
        const cover = plateCover(aspect);
        shown.repeat.set(cover.x, cover.y);
        shown.offset.set((1 - cover.x) / 2, (1 - cover.y) / 2);
      }

      const far = clamp01((walkerDistance(clamp01(p)) - NEAR) / (FAR - NEAR));
      grade.tint.value.set(...look.tint);
      grade.lift.value.set(...look.lift);
      grade.rim.value.set(...look.rim);
      grade.rimK.value = look.rimStrength;
      grade.haze.value.set(...look.haze);
      grade.hazeK.value = look.hazeStrength * far;
      grade.sat.value = look.saturation;
      const key = walkerKey(walkerDistance(clamp01(p)), mode);
      grade.gain.value = key.gain;
      grade.keyTop.value = look.keyTop;
      // the floor always shades her hem (a third of the most it may fall, more in the dark
      // venue); steep light from above shades it further
      grade.keyFall.value = Math.min(
        look.keyFall,
        look.keyFall * 0.35 + key.fall,
      );
      echoUniforms.uStrength.value = look.reflection;
      shadowMat.opacity = look.shadow;

      const seconds = clip?.still ? STILL_SECONDS : walkerFrame(p) / WALKER.fps;
      if (clip) clip.seek(seconds);
      const ready = (clip?.ready ?? false) && walkerMat.map !== null;
      walker.visible = ready;
      echo.visible = ready;
      contact.visible = ready;
      penumbra.visible = ready;
      if (ready) place(seconds, clamp01(p));

      placeVenueCamera(camera, aspect);
    },
    dispose() {
      clip?.dispose();
      materials.forEach((m) => m.dispose());
      geometries.forEach((g) => g.dispose());
      textures.forEach((t) => t.dispose());
      for (const entry of Object.values(plates)) entry.texture?.dispose();
    },
  };
}
