// Photoreal body scene (three.js): HDRI image-based lighting, ACES filmic
// tone mapping, soft shadow-catcher floor, MeshPhysicalMaterial skin.
// Framework-free so the harness and the React wrapper share one code path.
import {
  ACESFilmicToneMapping,
  Box3,
  CircleGeometry,
  Color,
  DataTexture,
  DirectionalLight,
  EquirectangularReflectionMapping,
  Material,
  Mesh,
  MeshPhysicalMaterial,
  MeshStandardMaterial,
  Object3D,
  PCFShadowMap,
  PMREMGenerator,
  MeshBasicMaterial,
  PerspectiveCamera,
  RGBAFormat,
  Scene,
  ShaderChunk,
  ShadowMaterial,
  SRGBColorSpace,
  Texture,
  UnsignedByteType,
  Vector3,
  WebGLRenderer,
} from "three";
import { applyGarmentLook, type GarmentLook } from "./garmentLook";
import { OrbitControls } from "three/examples/jsm/controls/OrbitControls.js";
import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";
import { HDRLoader } from "three/examples/jsm/loaders/HDRLoader.js";
import { N_ } from "@/i18n/marker";

export type BodyView = "front" | "side" | "back" | "free";

// glTF front is +Z; azimuth is measured around Y from the front.
export const VIEW_AZIMUTH: Record<Exclude<BodyView, "free">, number> = {
  front: 0,
  side: Math.PI / 2,
  back: Math.PI,
};

export const RING_PREFIX = "ring_";

export interface BodySceneOptions {
  container: HTMLElement;
  modelUrl: string;
  hdriUrl: string;
  showRings?: boolean;
  view?: BodyView;
  /** The garment material's look when the model loads (see setGarmentLook). */
  garment?: GarmentLook | null;
  /** The wearer's skin (sRGB hex): a body with plain skin and no skin picture takes it; a textured body keeps its own. */
  skin?: string | null;
  /** Called once when the model and lighting are ready. */
  onReady?: () => void;
  onError?: (error: Error) => void;
  /** Called when the user orbits away from a preset. */
  onViewChange?: (view: BodyView) => void;
  /** Aborting stops loading and releases the renderer. */
  signal?: AbortSignal;
}

/** `deep` for skin darker than the dark card's own tone, `light` otherwise; the stage backdrop is chosen from it. */
export type FigureTone = "deep" | "light";

/** Relative luminance at or above which skin is read as light; the exporter writes `apparule.skin_luminance` on the scene. */
export const LIGHT_SKIN_LUMINANCE = 0.2;

/** Relative luminance of an sRGB hex colour (#rrggbb). */
export function colourLuminance(hex: string): number {
  const [r, g, b] = [1, 3, 5].map((i) => {
    const c = parseInt(hex.slice(i, i + 2), 16) / 255;
    return c <= 0.04045 ? c / 12.92 : ((c + 0.055) / 1.055) ** 2.4;
  });
  return 0.2126 * r! + 0.7152 * g! + 0.0722 * b!;
}

/** Gives every plain "skin" material (no picture on it) the wearer's colour; returns how many were set. */
export function applySkinColour(root: Object3D, hex: string): number {
  let set = 0;
  root.traverse((o) => {
    const mesh = o as Mesh;
    if (!mesh.isMesh) return;
    for (const m of Array.isArray(mesh.material)
      ? mesh.material
      : [mesh.material]) {
      const skin = m as MeshPhysicalMaterial;
      if (skin.name !== "skin" || skin.map) continue;
      skin.color.set(hex);
      skin.needsUpdate = true;
      set += 1;
    }
  });
  return set;
}

/** The tone of the body: the exporter's own skin luminance, else the wearer's skin colour, else deep. */
export function figureTone(
  userData: Record<string, unknown>,
  skin?: string | null,
): FigureTone {
  const written = (
    userData.apparule as { skin_luminance?: unknown } | undefined
  )?.skin_luminance;
  const luminance =
    typeof written === "number" ? written : skin ? colourLuminance(skin) : null;
  return typeof luminance === "number" && luminance >= LIGHT_SKIN_LUMINANCE
    ? "light"
    : "deep";
}

export interface BodyScene {
  /** Skin tone class of the loaded model. */
  tone: FigureTone;
  setView(view: Exclude<BodyView, "free">): void;
  setRings(visible: boolean): void;
  /** Retints and re-surfaces the glb's "garment" material live; returns the materials changed. */
  setGarmentLook(look: GarmentLook): number;
  ringLabels(): { name: string; label: string; circumferenceCm: number }[];
  /** True when the loaded glb carries measurement-ring nodes. */
  hasRings(): boolean;
  dispose(): void;
}

export interface CameraPose {
  position: [number, number, number];
  target: [number, number, number];
}

/** Camera position for a preset view, framing a body of `height` metres. */
export function cameraPose(
  view: Exclude<BodyView, "free">,
  height: number,
  fovDeg: number,
  aspect: number,
): CameraPose {
  const target: [number, number, number] = [0, height * 0.5, 0];
  const fov = (fovDeg * Math.PI) / 180;
  // Fit the full height with 14% margin; widen for portrait containers
  // where the horizontal field of view is the limit (body is ~0.9 m wide
  // in an A-pose).
  const distV = (height * 1.14) / 2 / Math.tan(fov / 2);
  const hFov = 2 * Math.atan(Math.tan(fov / 2) * aspect);
  const distH = (1.0 * 1.14) / 2 / Math.tan(hFov / 2);
  const dist = Math.max(distV, distH);
  const az = VIEW_AZIMUTH[view];
  return {
    position: [Math.sin(az) * dist, height * 0.52, Math.cos(az) * dist],
    target,
  };
}

const DISPOSABLE_MAP_KEYS = [
  "map",
  "normalMap",
  "aoMap",
  "roughnessMap",
  "metalnessMap",
  "emissiveMap",
  "alphaMap",
  "clearcoatMap",
  "sheenColorMap",
] as const;

export function toPhysical(material: Material): MeshPhysicalMaterial {
  if (material instanceof MeshPhysicalMaterial) return material;
  // an unlit or basic material (the men and neutral models' measurement rings) has no PBR fields to copy:
  // it keeps its colour, picture and blending on a physical material instead of crashing the load
  if (!(material instanceof MeshStandardMaterial)) {
    const basic = material as Material & {
      color?: Color;
      map?: Texture | null;
    };
    const physical = new MeshPhysicalMaterial();
    Material.prototype.copy.call(physical, material);
    if (basic.color) physical.color.copy(basic.color);
    physical.map = basic.map ?? null;
    physical.name = material.name;
    material.dispose();
    return physical;
  }
  const source = material;
  const physical = new MeshPhysicalMaterial();
  MeshStandardMaterial.prototype.copy.call(physical, source);
  physical.name = source.name;
  source.dispose();
  return physical;
}

// Skin: subsurface-like warm sheen on top of the baked albedo and pore
// normals; thin clearcoat gives the oily highlight on forehead and nose.
export function tuneSkin(material: MeshPhysicalMaterial): void {
  material.envMapIntensity = 1.0;
  material.sheen = Math.max(material.sheen, 0.35);
  material.sheenRoughness = 0.55;
  if (material.sheenColor.getHex() === 0x000000) {
    material.sheenColor = new Color(0.55, 0.3, 0.24);
  }
  material.specularIntensity = 0.6;
  const wrapped = skinWrapChunk(ShaderChunk.lights_physical_pars_fragment);
  if (wrapped) {
    material.onBeforeCompile = (shader) => {
      shader.fragmentShader = shader.fragmentShader.replace(
        "#include <lights_physical_pars_fragment>",
        wrapped,
      );
    };
    material.customProgramCacheKey = () => "skin-wrap";
  }
}

// Hair is alpha-cut shells: coverage from the multisampled edge, so the cut is soft instead of a staircase of pixels.
export function tuneHair(material: MeshPhysicalMaterial): void {
  material.alphaToCoverage = material.alphaTest > 0;
  material.envMapIntensity = 0.9;
}

// Skin scatters light past the terminator, red furthest: the direct diffuse term wraps per channel.
export const DIRECT_DIFFUSE =
  "reflectedLight.directDiffuse += irradiance * diffuseBRDF * ( 1.0 - F );";
const SKIN_WRAP = `
	vec3 wrapped = clamp( ( vec3( dot( geometryNormal, directLight.direction ) ) + vec3( 0.5, 0.22, 0.12 ) ) / ( vec3( 1.0 ) + vec3( 0.5, 0.22, 0.12 ) ), 0.0, 1.0 );
	reflectedLight.directDiffuse += directLight.color * wrapped * wrapped * diffuseBRDF * ( 1.0 - F );`;

/** The physical-material lighting chunk with the wrapped skin diffuse, or null when this three.js build words it differently. */
export function skinWrapChunk(chunk: string): string | null {
  return chunk.includes(DIRECT_DIFFUSE)
    ? chunk.replace(DIRECT_DIFFUSE, SKIN_WRAP)
    : null;
}

export type SceneTheme = "light" | "dark";

/**
 * What the lit scene changes between themes: a dark card needs a stronger shadow and a touch more exposure, and a rim light
 * that draws pale skin on near-black. Deep skin stands in front of a lit backdrop instead, where a rim would only brighten
 * the edge it needs dark.
 */
export const THEME_LOOK: Record<
  SceneTheme,
  {
    shadow: number;
    contact: number;
    rim: number;
    rimDeep: number;
    exposure: number;
  }
> = {
  light: {
    shadow: 0.025,
    contact: 0.36,
    rim: 0.5,
    rimDeep: 0.5,
    exposure: 1.0,
  },
  dark: { shadow: 0.04, contact: 0.72, rim: 1.5, rimDeep: 0.15, exposure: 1.1 },
};

/** The colour scheme the design tokens set on the container: `light` unless they say `dark`. */
export function sceneTheme(element: Element): SceneTheme {
  return getComputedStyle(element).colorScheme.split(" ").includes("dark")
    ? "dark"
    : "light";
}

// A soft radial blob (alpha only) for the contact shadow under the feet.
export function contactTexture(): DataTexture {
  const n = 64;
  const data = new Uint8Array(n * n * 4);
  for (let y = 0; y < n; y++) {
    for (let x = 0; x < n; x++) {
      const d = Math.hypot((x + 0.5) / n - 0.5, (y + 0.5) / n - 0.5) * 2;
      const a = Math.max(0, 1 - d);
      data[(y * n + x) * 4 + 3] = Math.round(
        255 * a * a * a * (a * (a * 6 - 15) + 10),
      );
    }
  }
  const texture = new DataTexture(data, n, n, RGBAFormat, UnsignedByteType);
  texture.needsUpdate = true;
  return texture;
}

export function disposeMaterial(material: Material): void {
  const record = material as unknown as Record<string, unknown>;
  for (const key of DISPOSABLE_MAP_KEYS) {
    const texture = record[key];
    if (texture instanceof Texture) texture.dispose();
  }
  material.dispose();
}

const ABORTED = N_(
  "The 3D viewer was closed before the model finished loading.",
);

// Fetched here so that aborting cancels the download; the loaders then read the blob.
async function fetchObjectUrl(
  url: string,
  label: string,
  signal?: AbortSignal,
): Promise<string> {
  try {
    const response = await fetch(url, { signal });
    if (!response.ok) throw new Error(`HTTP ${response.status}`);
    return URL.createObjectURL(await response.blob());
  } catch (e) {
    throw signal?.aborted
      ? new Error(ABORTED)
      : new Error(`${label} failed: ${url}`, { cause: e });
  }
}

export async function loadHdri(
  url: string,
  signal?: AbortSignal,
  ready?: () => Promise<void>,
): Promise<Texture> {
  const objectUrl = await fetchObjectUrl(url, "HDRI", signal);
  try {
    await ready?.();
    return await new Promise<Texture>((resolve, reject) => {
      new HDRLoader().load(objectUrl, resolve, undefined, (e) =>
        reject(e instanceof Error ? e : new Error(`HDRI failed: ${url}`)),
      );
    });
  } finally {
    URL.revokeObjectURL(objectUrl);
  }
}

/** `ready` is awaited once the file is here and before it is parsed, so a caller can hold the parse off a scrolling page. */
export async function loadGltf(
  url: string,
  signal?: AbortSignal,
  ready?: () => Promise<void>,
): Promise<Object3D> {
  const objectUrl = await fetchObjectUrl(url, "Model", signal);
  try {
    await ready?.();
    return await new Promise<Object3D>((resolve, reject) => {
      new GLTFLoader().load(
        objectUrl,
        (gltf) => resolve(gltf.scene),
        undefined,
        (e) =>
          reject(e instanceof Error ? e : new Error(`Model failed: ${url}`)),
      );
    });
  } finally {
    URL.revokeObjectURL(objectUrl);
  }
}

export async function createBodyScene(
  options: BodySceneOptions,
): Promise<BodyScene> {
  const { container } = options;
  const renderer = new WebGLRenderer({
    antialias: true,
    alpha: true,
    powerPreference: "high-performance",
  });
  renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, 2));
  renderer.outputColorSpace = SRGBColorSpace;
  renderer.toneMapping = ACESFilmicToneMapping;
  renderer.toneMappingExposure = 1.0;
  renderer.shadowMap.enabled = true;
  renderer.shadowMap.type = PCFShadowMap;
  renderer.setClearColor(0x000000, 0);
  renderer.domElement.style.display = "block";
  renderer.domElement.style.width = "100%";
  renderer.domElement.style.height = "100%";
  container.appendChild(renderer.domElement);

  let disposed = false;
  let raf = 0;
  const scene = new Scene();
  const camera = new PerspectiveCamera(30, 1, 0.05, 50);
  const controls = new OrbitControls(camera, renderer.domElement);
  controls.enableDamping = true;
  controls.dampingFactor = 0.08;
  controls.enablePan = false;
  controls.minPolarAngle = Math.PI * 0.2;
  controls.maxPolarAngle = Math.PI * 0.62;
  // OrbitControls sets touch-action none on connect; vertical swipes must still scroll the page.
  renderer.domElement.style.touchAction = "pan-y";

  const pmrem = new PMREMGenerator(renderer);
  let envTarget: ReturnType<PMREMGenerator["fromEquirectangular"]> | null =
    null;
  let hdriTexture: Texture | null = null;
  let body: Object3D | null = null;
  let floor: Mesh | null = null;
  let contact: Mesh | null = null;
  let key: DirectionalLight | null = null;
  let rim: DirectionalLight | null = null;
  let stopTheme = () => {};
  const rings: Object3D[] = [];
  let bodyHeight = 1.7;
  let ringsVisible = options.showRings ?? false;

  let tween: {
    from: CameraPose;
    to: CameraPose;
    start: number;
    ms: number;
  } | null = null;

  const reducedMotion =
    typeof window.matchMedia === "function" &&
    window.matchMedia("(prefers-reduced-motion: reduce)").matches;

  const size = () => {
    const w = Math.max(1, container.clientWidth);
    const h = Math.max(1, container.clientHeight);
    renderer.setSize(w, h, false);
    camera.aspect = w / h;
    camera.updateProjectionMatrix();
  };

  const poseFor = (view: Exclude<BodyView, "free">) =>
    cameraPose(view, bodyHeight, camera.fov, camera.aspect);

  const applyPose = (pose: CameraPose) => {
    camera.position.set(...pose.position);
    controls.target.set(...pose.target);
    controls.update();
  };

  const setView = (view: Exclude<BodyView, "free">) => {
    const to = poseFor(view);
    if (reducedMotion) {
      tween = null;
      applyPose(to);
      return;
    }
    tween = {
      from: {
        position: camera.position.toArray() as [number, number, number],
        target: controls.target.toArray() as [number, number, number],
      },
      to,
      start: performance.now(),
      ms: 650,
    };
  };

  const resize = new ResizeObserver(() => {
    size();
  });
  resize.observe(container);
  size();

  const cleanup = () => {
    if (disposed) return;
    disposed = true;
    cancelAnimationFrame(raf);
    resize.disconnect();
    controls.dispose();
    if (body) {
      body.traverse((o) => {
        const mesh = o as Mesh;
        if (mesh.isMesh) {
          mesh.geometry.dispose();
          const mats = Array.isArray(mesh.material)
            ? mesh.material
            : [mesh.material];
          mats.forEach(disposeMaterial);
        }
      });
    }
    if (floor) {
      floor.geometry.dispose();
      (floor.material as Material).dispose();
    }
    if (contact) {
      contact.geometry.dispose();
      const material = contact.material as MeshBasicMaterial;
      material.map?.dispose();
      material.dispose();
    }
    stopTheme();
    key?.shadow.map?.dispose();
    envTarget?.dispose();
    hdriTexture?.dispose();
    pmrem.dispose();
    renderer.dispose();
    renderer.forceContextLoss();
    renderer.domElement.remove();
  };

  try {
    if (options.signal?.aborted) throw new Error(ABORTED);
    const [hdri, model] = await Promise.all([
      loadHdri(options.hdriUrl, options.signal),
      loadGltf(options.modelUrl, options.signal),
    ]);
    if (options.signal?.aborted) {
      hdri.dispose();
      throw new Error(ABORTED);
    }
    hdri.mapping = EquirectangularReflectionMapping;
    hdriTexture = hdri;
    envTarget = pmrem.fromEquirectangular(hdri);
    scene.environment = envTarget.texture;
    scene.environmentIntensity = 1.0;

    body = model;
    model.traverse((o) => {
      if (o.name.startsWith(RING_PREFIX)) {
        rings.push(o);
        o.visible = ringsVisible;
      }
      const mesh = o as Mesh;
      if (!mesh.isMesh) return;
      const isRing = o.name.startsWith(RING_PREFIX);
      mesh.castShadow = !isRing;
      mesh.receiveShadow = !isRing;
      if (isRing) return;
      const next = (
        Array.isArray(mesh.material) ? mesh.material : [mesh.material]
      ).map((m) => {
        const physical = toPhysical(m);
        // the 13 Dec models carry the head on its own material
        if (physical.name === "skin" || physical.name === "skin_head")
          tuneSkin(physical);
        if (physical.name.startsWith("hair")) tuneHair(physical);
        return physical;
      });
      mesh.material = next.length === 1 ? next[0] : next;
    });
    if (options.skin) applySkinColour(model, options.skin);
    if (options.garment) applyGarmentLook(model, options.garment);
    scene.add(model);

    const box = new Box3().setFromObject(model);
    const dims = box.getSize(new Vector3());
    bodyHeight = dims.y || 1.7;
    // Stand the body on the floor at the origin.
    model.position.y -= box.min.y;

    floor = new Mesh(
      new CircleGeometry(bodyHeight * 0.4, 64),
      new ShadowMaterial({ opacity: THEME_LOOK.light.shadow }),
    );
    floor.rotation.x = -Math.PI / 2;
    floor.receiveShadow = true;
    scene.add(floor);
    // Contact shadow: the soft dark pool a body leaves on the floor, where the cast shadow is thin.
    contact = new Mesh(
      new CircleGeometry(bodyHeight * 0.17, 48),
      new MeshBasicMaterial({
        map: contactTexture(),
        color: 0x000000,
        transparent: true,
        opacity: THEME_LOOK.light.contact,
        depthWrite: false,
      }),
    );
    contact.rotation.x = -Math.PI / 2;
    contact.scale.set(1, 0.5, 1);
    contact.position.y = 0.002;
    scene.add(contact);

    key = new DirectionalLight(0xfff2e6, 1.6);
    key.position.set(bodyHeight * 0.25, bodyHeight * 2.8, bodyHeight * 0.9);
    key.castShadow = true;
    key.shadow.mapSize.set(2048, 2048);
    key.shadow.radius = 8;
    key.shadow.bias = -0.0004;
    key.shadow.normalBias = 0.01;
    const s = bodyHeight * 0.75;
    Object.assign(key.shadow.camera, {
      left: -s,
      right: s,
      top: s,
      bottom: -s,
      near: 0.1,
      far: bodyHeight * 6,
    });
    key.target.position.set(0, bodyHeight * 0.5, 0);
    scene.add(key, key.target);

    // Rim light from behind and to the side: it draws the silhouette on a dark card.
    rim = new DirectionalLight(0xdfe8ff, THEME_LOOK.light.rim);
    rim.position.set(-bodyHeight * 1.4, bodyHeight * 1.5, -bodyHeight * 1.6);
    rim.target.position.set(0, bodyHeight * 0.5, 0);
    scene.add(rim, rim.target);

    const applyTheme = () => {
      const look = THEME_LOOK[sceneTheme(container)];
      renderer.toneMappingExposure = look.exposure;
      (floor?.material as ShadowMaterial).opacity = look.shadow;
      (contact?.material as MeshBasicMaterial).opacity = look.contact;
      if (rim) {
        rim.intensity =
          figureTone(
            (body?.userData ?? {}) as Record<string, unknown>,
            options.skin,
          ) === "deep"
            ? look.rimDeep
            : look.rim;
      }
    };
    applyTheme();
    const watch = new MutationObserver(applyTheme);
    watch.observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["data-theme"],
    });
    const scheme =
      typeof window.matchMedia === "function"
        ? window.matchMedia("(prefers-color-scheme: dark)")
        : null;
    scheme?.addEventListener("change", applyTheme);
    stopTheme = () => {
      watch.disconnect();
      scheme?.removeEventListener("change", applyTheme);
    };

    applyPose(
      poseFor(options.view === "free" ? "front" : (options.view ?? "front")),
    );
    controls.minDistance = bodyHeight * 0.9;
    controls.maxDistance = bodyHeight * 4;
    controls.addEventListener("start", () => {
      tween = null;
      options.onViewChange?.("free");
    });
  } catch (error) {
    cleanup();
    throw error instanceof Error ? error : new Error(String(error));
  }

  const frame = (now: number) => {
    if (disposed) return;
    if (tween) {
      const t = Math.min(1, (now - tween.start) / tween.ms);
      const e = t < 0.5 ? 4 * t * t * t : 1 - Math.pow(-2 * t + 2, 3) / 2;
      // Interpolate around the target (azimuth), not through the body.
      const f = tween.from;
      const g = tween.to;
      const a0 = Math.atan2(
        f.position[0] - f.target[0],
        f.position[2] - f.target[2],
      );
      const a1 = Math.atan2(
        g.position[0] - g.target[0],
        g.position[2] - g.target[2],
      );
      let d = a1 - a0;
      while (d > Math.PI) d -= 2 * Math.PI;
      while (d < -Math.PI) d += 2 * Math.PI;
      const r0 = Math.hypot(
        f.position[0] - f.target[0],
        f.position[2] - f.target[2],
      );
      const r1 = Math.hypot(
        g.position[0] - g.target[0],
        g.position[2] - g.target[2],
      );
      const a = a0 + d * e;
      const r = r0 + (r1 - r0) * e;
      const ty = f.target[1] + (g.target[1] - f.target[1]) * e;
      const py = f.position[1] + (g.position[1] - f.position[1]) * e;
      controls.target.set(0, ty, 0);
      camera.position.set(Math.sin(a) * r, py, Math.cos(a) * r);
      if (t >= 1) tween = null;
    }
    controls.update();
    renderer.render(scene, camera);
    raf = requestAnimationFrame(frame);
  };
  raf = requestAnimationFrame(frame);
  renderer.domElement.addEventListener("webglcontextlost", (e) => {
    if (disposed) return;
    e.preventDefault();
    // The loop and every GPU resource are released here, not when the component unmounts.
    cleanup();
    options.onError?.(new Error("WebGL context lost"));
  });
  options.onReady?.();

  return {
    tone: figureTone(
      (body?.userData ?? {}) as Record<string, unknown>,
      options.skin,
    ),
    setView,
    setGarmentLook(look: GarmentLook) {
      return body ? applyGarmentLook(body, look) : 0;
    },
    setRings(visible: boolean) {
      ringsVisible = visible;
      rings.forEach((r) => {
        r.visible = visible;
      });
    },
    hasRings() {
      return rings.length > 0;
    },
    ringLabels() {
      return rings.map((r) => {
        const extras = (r.userData ?? {}) as Record<string, unknown>;
        return {
          name: r.name.slice(RING_PREFIX.length),
          label: typeof extras.label === "string" ? extras.label : r.name,
          circumferenceCm:
            typeof extras.circumference_cm === "number"
              ? extras.circumference_cm
              : 0,
        };
      });
    },
    dispose: cleanup,
  };
}
