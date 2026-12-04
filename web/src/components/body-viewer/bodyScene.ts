// Photoreal body scene (three.js): HDRI image-based lighting, ACES filmic
// tone mapping, soft shadow-catcher floor, MeshPhysicalMaterial skin.
// Framework-free so the harness and the React wrapper share one code path.
import {
  ACESFilmicToneMapping,
  Box3,
  CircleGeometry,
  Color,
  DirectionalLight,
  EquirectangularReflectionMapping,
  Material,
  Mesh,
  MeshPhysicalMaterial,
  MeshStandardMaterial,
  Object3D,
  PCFShadowMap,
  PMREMGenerator,
  PerspectiveCamera,
  Scene,
  ShadowMaterial,
  SRGBColorSpace,
  Texture,
  Vector3,
  WebGLRenderer,
} from "three";
import { OrbitControls } from "three/examples/jsm/controls/OrbitControls.js";
import { GLTFLoader } from "three/examples/jsm/loaders/GLTFLoader.js";
import { HDRLoader } from "three/examples/jsm/loaders/HDRLoader.js";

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
  /** Called once when the model and lighting are ready. */
  onReady?: () => void;
  onError?: (error: Error) => void;
  /** Called when the user orbits away from a preset. */
  onViewChange?: (view: BodyView) => void;
  /** Aborting stops loading and releases the renderer. */
  signal?: AbortSignal;
}

export interface BodyScene {
  setView(view: Exclude<BodyView, "free">): void;
  setRings(visible: boolean): void;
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

function toPhysical(material: Material): MeshPhysicalMaterial {
  if (material instanceof MeshPhysicalMaterial) return material;
  const source = material as MeshStandardMaterial;
  const physical = new MeshPhysicalMaterial();
  MeshStandardMaterial.prototype.copy.call(physical, source);
  physical.name = source.name;
  source.dispose();
  return physical;
}

// Skin: subsurface-like warm sheen on top of the baked albedo and pore
// normals; thin clearcoat gives the oily highlight on forehead and nose.
function tuneSkin(material: MeshPhysicalMaterial): void {
  material.envMapIntensity = 1.0;
  material.sheen = Math.max(material.sheen, 0.35);
  material.sheenRoughness = 0.55;
  if (material.sheenColor.getHex() === 0x000000) {
    material.sheenColor = new Color(0.55, 0.3, 0.24);
  }
  material.specularIntensity = 0.6;
}

function disposeMaterial(material: Material): void {
  const record = material as unknown as Record<string, unknown>;
  for (const key of DISPOSABLE_MAP_KEYS) {
    const texture = record[key];
    if (texture instanceof Texture) texture.dispose();
  }
  material.dispose();
}

const ABORTED = "The 3D viewer was closed before the model finished loading.";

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

async function loadHdri(url: string, signal?: AbortSignal): Promise<Texture> {
  const objectUrl = await fetchObjectUrl(url, "HDRI", signal);
  try {
    return await new Promise<Texture>((resolve, reject) => {
      new HDRLoader().load(objectUrl, resolve, undefined, (e) =>
        reject(e instanceof Error ? e : new Error(`HDRI failed: ${url}`)),
      );
    });
  } finally {
    URL.revokeObjectURL(objectUrl);
  }
}

async function loadGltf(url: string, signal?: AbortSignal): Promise<Object3D> {
  const objectUrl = await fetchObjectUrl(url, "Model", signal);
  try {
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
  let key: DirectionalLight | null = null;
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
        if (physical.name === "skin") tuneSkin(physical);
        return physical;
      });
      mesh.material = next.length === 1 ? next[0] : next;
    });
    scene.add(model);

    const box = new Box3().setFromObject(model);
    const dims = box.getSize(new Vector3());
    bodyHeight = dims.y || 1.7;
    // Stand the body on the floor at the origin.
    model.position.y -= box.min.y;

    floor = new Mesh(
      new CircleGeometry(bodyHeight * 1.1, 64),
      new ShadowMaterial({ opacity: 0.2 }),
    );
    floor.rotation.x = -Math.PI / 2;
    floor.receiveShadow = true;
    scene.add(floor);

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
    setView,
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
