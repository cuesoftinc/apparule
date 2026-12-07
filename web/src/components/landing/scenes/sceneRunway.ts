// Scene 3, a runway walk: a rendered runway venue (a Blender plate drawn as the
// backdrop) with a real 3D model walking down it, candidate B on her own rig,
// her catwalk motion-captured and her skirt a baked cloth simulation. The
// camera is the plate's camera, so her feet follow the lacquer's perspective;
// the plate's own spots light her (the ones whose pools she is walking
// through, the strongest casting her shadow onto the lacquer), the venue round
// her lights and reflects in her, and the lacquer shows her upside down,
// blurred the further it falls from her feet. Scroll walks her towards the
// camera: the walk clip advances exactly as far as her root moves, so her
// planted foot never slides.
import {
  AgXToneMapping,
  CanvasTexture,
  Color,
  EquirectangularReflectionMapping,
  LinearFilter,
  LinearMipmapLinearFilter,
  Mesh,
  MeshBasicMaterial,
  PerspectiveCamera,
  PlaneGeometry,
  PMREMGenerator,
  Scene,
  ShadowMaterial,
  SpotLight,
  SRGBColorSpace,
  Texture,
  TextureLoader,
  Vector2,
  Vector3,
  type Material,
  type Object3D,
  type ToneMapping,
  type WebGLRenderer,
} from "three";
import { Reflector } from "three/examples/jsm/objects/Reflector.js";
import { loadHdri } from "@/components/body-viewer/bodyScene";
import { clamp01 } from "./scene-math";
import type { LandingScene, SceneKit, SceneTheme } from "./stage";
import { loadWalker, type Walker } from "./runwayWalker";
import {
  frontLight,
  placeVenueCamera,
  plateCover,
  spotReach,
  VENUE,
  venueExposure,
  venueSpots,
  walkerDistance,
  walkTime,
  type Spot,
  type VenueMode,
} from "./venue";

type Mode = VenueMode;

/** How the lacquer shows her, the shadows she leaves on it and the plate's film look on her. */
export const FLOOR_LOOK: Record<
  Mode,
  {
    reflection: number;
    /** How much of a blocked spot's light her shadow takes away, and the light on the lacquer
     * from everything but the spots (the washes, the pale hall's bounce), in the spots' units. */
    shadow: number;
    ambient: number;
    contact: number;
    grain: number;
    black: number;
  }
> = {
  light: {
    reflection: 0.45,
    shadow: 0.85,
    ambient: 60,
    contact: 0.5,
    grain: 0.028,
    black: 7 / 255,
  },
  dark: {
    reflection: 0.6,
    shadow: 0.85,
    ambient: 2.5,
    contact: 0.7,
    grain: 0.042,
    black: 7 / 255,
  },
};

// Soft radial falloff used for the contact shadows.
function radialTexture() {
  const size = 128;
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (ctx) {
    const g = ctx.createRadialGradient(
      size / 2,
      size / 2,
      0,
      size / 2,
      size / 2,
      size / 2,
    );
    g.addColorStop(0, "rgba(0,0,0,1)");
    g.addColorStop(0.45, "rgba(0,0,0,0.55)");
    g.addColorStop(1, "rgba(0,0,0,0)");
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, size, size);
  }
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  return texture;
}

// Her reflection in the lacquer: the mirrored view of her alone, blurred more the further the
// floor point is from her feet, faded with that distance and towards the runway's edges.
const MIRROR_SHADER = {
  name: "LacquerReflection",
  uniforms: {
    color: { value: null },
    tDiffuse: { value: null },
    textureMatrix: { value: null },
    uStrength: { value: 0.3 },
    uHerZ: { value: 0 },
    uTexel: { value: new Vector2(1 / 512, 1 / 512) },
  },
  vertexShader: /* glsl */ `
    uniform mat4 textureMatrix;
    varying vec4 vUv;
    varying vec3 vWorld;
    void main() {
      vUv = textureMatrix * vec4(position, 1.0);
      vec4 w = modelMatrix * vec4(position, 1.0);
      vWorld = w.xyz;
      gl_Position = projectionMatrix * viewMatrix * w;
    }`,
  fragmentShader: /* glsl */ `
    uniform sampler2D tDiffuse;
    uniform float uStrength;
    uniform float uHerZ;
    uniform vec2 uTexel;
    varying vec4 vUv;
    varying vec3 vWorld;
    const vec2 TAPS[12] = vec2[12](
      vec2(-0.326, -0.406), vec2(-0.840, -0.074), vec2(-0.696, 0.457),
      vec2(-0.203, 0.621), vec2(0.962, -0.195), vec2(0.473, -0.480),
      vec2(0.519, 0.767), vec2(0.185, -0.893), vec2(0.507, 0.064),
      vec2(0.896, 0.412), vec2(-0.322, -0.933), vec2(-0.792, -0.598));
    void main() {
      vec2 uv = vUv.xy / vUv.w;
      float ahead = vWorld.z - uHerZ;
      // the lacquer's gloss: sharp at her feet, softer the further the floor is from them
      float lod = log2(1.0 + max(ahead, 0.0) * 3.0);
      float radius = exp2(lod) * 1.2;
      vec4 acc = texture2D(tDiffuse, uv, lod);
      for (int i = 0; i < 12; i++) acc += texture2D(tDiffuse, uv + TAPS[i] * uTexel * radius, lod);
      acc /= 13.0;
      float edge = 1.0 - smoothstep(0.95, 1.2, abs(vWorld.x));
      float near = exp(-max(ahead, 0.0) / 1.3) * smoothstep(-0.7, 0.0, ahead);
      float a = acc.a * uStrength * edge * near;
      gl_FragColor = vec4(acc.rgb / max(acc.a, 0.001), a);
      #include <tonemapping_fragment>
      #include <colorspace_fragment>
    }`,
};

// Her shadow on the lacquer: what share of the light reaching each point of the floor her body
// blocks, from the spot that casts it, against all the spots and the room's own light, so
// it is deep in a pool on the black lacquer, faint where the hall's light fills it, and gone
// outside the pools.
const CATCHER_VERTEX = [
  "#include <project_vertex>",
  "#include <project_vertex>\n  vMvPos = mvPosition.xyz;",
] as const;
const CATCHER_FRAGMENT = /* glsl */ `
  #include <logdepthbuf_fragment>
  vec3 up = normalize((viewMatrix * vec4(0.0, 1.0, 0.0, 0.0)).xyz);
  float total = uAmbient;
  float blocked = 0.0;
  #if NUM_SPOT_LIGHTS > 0
  vec3 toLight;
  float far;
  float reach;
  #pragma unroll_loop_start
  for (int i = 0; i < NUM_SPOT_LIGHTS; i++) {
    toLight = spotLights[ i ].position - vMvPos;
    far = length(toLight);
    toLight /= far;
    reach = dot(spotLights[ i ].color, vec3(0.2126, 0.7152, 0.0722))
      * smoothstep(spotLights[ i ].coneCos, spotLights[ i ].penumbraCos, dot(toLight, spotLights[ i ].direction))
      * max(dot(up, toLight), 0.0) / (far * far);
    total += reach;
    #if defined( USE_SHADOWMAP ) && ( UNROLLED_LOOP_INDEX < NUM_SPOT_LIGHT_SHADOWS )
    blocked += reach * (1.0 - getShadow( spotShadowMap[ i ], spotLightShadows[ i ].shadowMapSize, spotLightShadows[ i ].shadowIntensity, spotLightShadows[ i ].shadowBias, spotLightShadows[ i ].shadowRadius, vSpotLightCoord[ i ] ));
    #endif
  }
  #pragma unroll_loop_end
  #endif
  gl_FragColor = vec4(color, opacity * clamp(blocked / total, 0.0, 1.0));`;

// The plate's film finish on her: its grain, its warm-light tint and its lifted black.
const FINISH = /* glsl */ `
  #include <dithering_fragment>
  {
    float n = fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5;
    gl_FragColor.rgb = gl_FragColor.rgb * vec3(1.015, 1.0, 0.985) + n * uGrain;
    gl_FragColor.rgb = uBlack + clamp(gl_FragColor.rgb, 0.0, 1.0) * (1.0 - uBlack);
  }`;

export function createRunwayScene(kit: SceneKit): LandingScene {
  const scene = new Scene();
  const camera = new PerspectiveCamera(VENUE.fov, 1, 0.1, 80);
  const fallback = new Color();
  scene.background = fallback;
  const lite = kit.lite;

  const materials: Material[] = [];
  const geometries: { dispose(): void }[] = [];
  const textures: { dispose(): void }[] = [];

  // ---- the plate: one full-frame quad per theme, drawn behind everything ----
  const plateGeo = new PlaneGeometry(2, 2);
  geometries.push(plateGeo);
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

  // ---- the venue's light round her: an HDR of the hall from her walk, per theme ----
  const envs: Partial<Record<Mode, Texture | "loading">> = {};
  const pmrem = new PMREMGenerator(kit.renderer);
  const loadEnv = (mode: Mode) => {
    if (envs[mode]) return;
    envs[mode] = "loading";
    loadHdri(VENUE.env[mode])
      .then((hdri) => {
        hdri.mapping = EquirectangularReflectionMapping;
        const target = pmrem.fromEquirectangular(hdri);
        hdri.dispose();
        envs[mode] = target.texture;
        textures.push(target);
        kit.invalidate();
      })
      .catch(() => {
        delete envs[mode];
      });
  };

  // ---- the spots: the plate's own, the ones that reach her now; the strongest casts her shadow ----
  const SPOT_COUNT = lite ? 4 : 6;
  const spots: SpotLight[] = [];
  for (let i = 0; i < SPOT_COUNT; i++) {
    const light = new SpotLight(0xffffff, 0, 0, 0.2, 0.4, 2);
    if (i === 0) {
      light.castShadow = true;
      light.shadow.mapSize.set(lite ? 512 : 1024, lite ? 512 : 1024);
      light.shadow.camera.near = 1;
      light.shadow.camera.far = 16;
      light.shadow.bias = -0.0004;
      light.shadow.normalBias = 0.02;
      light.shadow.radius = lite ? 2 : 3;
    }
    scene.add(light, light.target);
    spots.push(light);
  }
  const front = new SpotLight(0xffffff, 0, 0, 1, 1, 2);
  scene.add(front, front.target);
  const setSpot = (light: SpotLight, spot: Spot) => {
    light.position.set(...spot.position);
    light.target.position.set(...spot.target);
    light.target.updateMatrixWorld();
    light.intensity = spot.intensity;
    light.angle = spot.angle;
    light.penumbra = spot.penumbra;
    light.color.setRGB(...spot.color);
  };

  // ---- the lacquer under her: her shadows, her contact with it, her reflection ----
  const shadowGeo = new PlaneGeometry(2.4, 30);
  geometries.push(shadowGeo);
  const shadowMat = new ShadowMaterial({ opacity: 0.5, depthWrite: false });
  const ambient = { value: 1 };
  shadowMat.onBeforeCompile = (shader) => {
    shader.uniforms.uAmbient = ambient;
    shader.vertexShader = shader.vertexShader
      .replace("void main() {", "varying vec3 vMvPos;\nvoid main() {")
      .replace(...CATCHER_VERTEX);
    shader.fragmentShader = shader.fragmentShader
      .replace(
        "void main() {",
        "uniform float uAmbient;\nvarying vec3 vMvPos;\nvoid main() {",
      )
      .replace(
        /#include <logdepthbuf_fragment>\s*gl_FragColor = [^;]*;/,
        CATCHER_FRAGMENT,
      );
  };
  shadowMat.customProgramCacheKey = () => "runway-catcher";
  materials.push(shadowMat);
  const catcher = new Mesh(shadowGeo, shadowMat);
  catcher.rotation.x = -Math.PI / 2;
  catcher.position.set(0, 0.001, -12);
  catcher.receiveShadow = true;
  catcher.renderOrder = -4;
  scene.add(catcher);

  const blobTexture = radialTexture();
  textures.push(blobTexture);
  const blobGeo = new PlaneGeometry(1, 1);
  geometries.push(blobGeo);
  const blob = (opacity: number) => {
    const mat = new MeshBasicMaterial({
      map: blobTexture,
      color: 0x000000,
      transparent: true,
      depthWrite: false,
      opacity,
      toneMapped: false,
    });
    materials.push(mat);
    const mesh = new Mesh(blobGeo, mat);
    mesh.rotation.x = -Math.PI / 2;
    mesh.renderOrder = -3;
    mesh.visible = false;
    scene.add(mesh);
    return mesh;
  };
  const footBlobs = [blob(0.6), blob(0.6)];
  const bodyBlob = blob(0.5);

  const mirrorGeo = new PlaneGeometry(2.4, 30);
  geometries.push(mirrorGeo);
  const size = lite ? 256 : 512;
  const mirror = new Reflector(mirrorGeo, {
    shader: MIRROR_SHADER,
    textureWidth: size,
    textureHeight: size,
    clipBias: 0.002,
    multisample: 0,
  });
  const mirrorMat = mirror.material as Material & {
    uniforms: Record<string, { value: unknown }>;
  };
  mirrorMat.transparent = true;
  mirrorMat.depthWrite = false;
  (mirrorMat.uniforms.uTexel.value as Vector2).set(1 / size, 1 / size);
  // mip levels of the mirrored view, for the gloss to soften with distance
  const mirrorTexture = mirror.getRenderTarget().texture;
  mirrorTexture.generateMipmaps = true;
  mirrorTexture.minFilter = LinearMipmapLinearFilter;
  mirror.rotation.x = -Math.PI / 2;
  mirror.position.set(0, 0.0005, -12);
  mirror.renderOrder = -5;
  mirror.visible = false;
  scene.add(mirror);
  // the mirrored pass shows her alone on a clear background
  const floorOnly: Object3D[] = [catcher, bodyBlob, ...footBlobs];
  const reflect = mirror.onBeforeRender.bind(mirror);
  mirror.onBeforeRender = (renderer, s, c, ...rest) => {
    const shown = [plates.light.mesh, plates.dark.mesh, ...floorOnly].map(
      (o) => o.visible,
    );
    const background = scene.background;
    scene.background = null;
    for (const o of [plates.light.mesh, plates.dark.mesh, ...floorOnly])
      o.visible = false;
    reflect(renderer, s, c, ...rest);
    [plates.light.mesh, plates.dark.mesh, ...floorOnly].forEach((o, i) => {
      o.visible = shown[i];
    });
    scene.background = background;
  };

  // ---- tone mapping: the render's AgX at its exposure, for this scene alone ----
  let depth = 0;
  let saved: { mapping: ToneMapping; exposure: number } | null = null;
  let exposure = 1;
  scene.onBeforeRender = (renderer: WebGLRenderer) => {
    if (depth++ > 0) return;
    saved = {
      mapping: renderer.toneMapping,
      exposure: renderer.toneMappingExposure,
    };
    renderer.toneMapping = AgXToneMapping;
    renderer.toneMappingExposure = exposure;
  };
  scene.onAfterRender = (renderer: WebGLRenderer) => {
    if (--depth > 0 || !saved) return;
    renderer.toneMapping = saved.mapping;
    renderer.toneMappingExposure = saved.exposure;
    saved = null;
  };

  // ---- her ----
  const finish = { uGrain: { value: 0.03 }, uBlack: { value: 7 / 255 } };
  let walker: Walker | null = null;
  let loading: AbortController | null = null;
  let compiled = false;
  let compiling = false;
  const eyesAt = new Vector3(0, VENUE.eye, 0);
  const allSpots = { light: venueSpots("light"), dark: venueSpots("dark") };
  const fronts = { light: frontLight("light"), dark: frontLight("dark") };

  const place = (p: number, mode: Mode) => {
    if (!walker) return;
    const d = walkerDistance(p);
    walker.root.position.set(0, 0, -d);
    walker.pose(walkTime(p, walker.stride));
    walker.look(eyesAt);

    // the spots whose light reaches her now, the strongest casting her shadow
    const chest: [number, number, number] = [0, 1.3, -d];
    const ranked = allSpots[mode]
      .map((spot) => ({
        spot,
        reach:
          spotReach(spot, chest, [0, 0, 1]) + spotReach(spot, chest, [0, 1, 0]),
      }))
      .sort((a, b) => b.reach - a.reach);
    spots.forEach((light, i) => setSpot(light, ranked[i].spot));
    setSpot(front, fronts[mode]);

    // contact: a soft dark under each shoe as it nears the lacquer, and under her skirt
    walker.feet().forEach(({ heel, toe }, i) => {
      const m = footBlobs[i];
      const low = Math.max(0, Math.min(heel.y, toe.y) - 0.02);
      m.position.set((heel.x + toe.x) / 2, 0.0016, (heel.z + toe.z) / 2);
      m.rotation.z = Math.atan2(toe.x - heel.x, toe.z - heel.z);
      m.scale.set(0.16 * (1 + low * 3), 0.3 * (1 + low * 3), 1);
      (m.material as MeshBasicMaterial).opacity =
        FLOOR_LOOK[mode].contact * (1 - clamp01(low / 0.12));
      m.visible = true;
    });
    const pelvis = walker.pelvis();
    bodyBlob.position.set(pelvis.x, 0.0012, pelvis.z - 0.04);
    bodyBlob.scale.set(0.86, 0.7, 1);
    (bodyBlob.material as MeshBasicMaterial).opacity =
      FLOOR_LOOK[mode].contact * 0.75;
    bodyBlob.visible = true;
    mirrorMat.uniforms.uHerZ.value = -d;
  };

  const start = () => {
    if (loading) return;
    loading = new AbortController();
    loadWalker(VENUE.walker, loading.signal)
      .then((w) => {
        walker = w;
        for (const mat of w.materials) {
          mat.onBeforeCompile = (shader) => {
            Object.assign(shader.uniforms, finish);
            shader.fragmentShader = shader.fragmentShader
              .replace(
                "void main() {",
                "uniform float uGrain;\nuniform float uBlack;\nvoid main() {",
              )
              .replace("#include <dithering_fragment>", FINISH);
          };
          mat.customProgramCacheKey = () => "runway-walker";
          mat.needsUpdate = true;
        }
        scene.add(w.root);
        kit.invalidate();
      })
      .catch(() => {
        loading = null;
      });
  };

  return {
    scene,
    camera,
    activate() {
      start();
    },
    update(progress: number, aspect: number, theme: SceneTheme) {
      // Reduce Motion shows her at one still moment, mid-stride
      const p = matchMedia("(prefers-reduced-motion: reduce)").matches
        ? VENUE.stillProgress
        : clamp01(progress);
      const mode: Mode = theme.mode === "dark" ? "dark" : "light";
      fallback.set(mode === "dark" ? 0x121010 : 0x4a423c);
      loadPlate(mode);
      loadEnv(mode);
      for (const key of ["light", "dark"] as const) {
        plates[key].mesh.visible = key === mode && plates[key].mat.map !== null;
      }
      const shown = plates[mode].texture;
      if (shown && shown.image) {
        const cover = plateCover(aspect);
        shown.repeat.set(cover.x, cover.y);
        shown.offset.set((1 - cover.x) / 2, (1 - cover.y) / 2);
      }
      const env = envs[mode];
      scene.environment = env && env !== "loading" ? env : null;
      scene.environmentIntensity = 1;
      exposure = 2 ** venueExposure(mode);
      const look = FLOOR_LOOK[mode];
      shadowMat.opacity = look.shadow;
      ambient.value = look.ambient;
      mirrorMat.uniforms.uStrength.value = look.reflection;
      finish.uGrain.value = look.grain;
      finish.uBlack.value = look.black;

      // her shaders are built off the main thread first, so the page never stalls on them
      if (walker && scene.environment && !compiled && !compiling) {
        compiling = true;
        place(p, mode);
        const renderer = kit.renderer;
        const before = renderer.toneMapping;
        renderer.toneMapping = AgXToneMapping;
        for (const o of [walker.root, mirror, catcher]) o.visible = true;
        const done = renderer.compileAsync(scene, camera);
        renderer.toneMapping = before;
        done
          .catch(() => undefined)
          .then(() => {
            compiled = true;
            kit.invalidate();
          });
      }
      const ready = walker !== null && scene.environment !== null && compiled;
      if (walker) walker.root.visible = ready;
      mirror.visible = ready;
      catcher.visible = ready;
      if (ready) place(p, mode);
      else for (const o of [bodyBlob, ...footBlobs]) o.visible = false;
      placeVenueCamera(camera, aspect);
    },
    dispose() {
      loading?.abort();
      walker?.dispose();
      mirror.dispose();
      pmrem.dispose();
      materials.forEach((m) => m.dispose());
      geometries.forEach((g) => g.dispose());
      textures.forEach((t) => t.dispose());
      for (const entry of Object.values(plates)) entry.texture?.dispose();
      for (const env of Object.values(envs))
        if (env && env !== "loading") env.dispose();
    },
  };
}
