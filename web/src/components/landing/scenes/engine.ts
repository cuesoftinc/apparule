// One WebGL renderer for the whole landing page. It draws the scene a
// surface asks for at the progress it asks for, then copies the frame into
// that surface's 2D canvas, so any number of scene canvases share one GPU
// context. three.js, the model and the textures load with this module only.
import {
  ACESFilmicToneMapping,
  EquirectangularReflectionMapping,
  PMREMGenerator,
  SRGBColorSpace,
  Texture,
  Vector2,
  WebGLRenderer,
} from "three";
import { THEME_LOOK, loadHdri } from "@/components/body-viewer/bodyScene";
import { loadBody } from "./body";
import { createGarment } from "./garment";
import { createBodyScene } from "./sceneBody";
import { createGarmentScene } from "./sceneGarment";
import type { SceneId } from "./scene-math";
import {
  readTheme,
  type LandingScene,
  type SceneKit,
  type SceneTheme,
} from "./stage";

export interface EngineAssets {
  model: string;
  modelMan: string;
  hdri: string;
  fabric: string;
  garmentModel: string;
  garmentMotion: string;
  garmentSketch: string;
  photoFront: string;
  photoSide: string;
  manFront: string;
  manSide: string;
}

export interface EngineOptions {
  assets: EngineAssets;
  /** Phones: fewer vertices, smaller shadow maps, lower pixel ratio; edges stay antialiased. */
  lite: boolean;
  /** A scene has new content (a video frame) and needs drawing. */
  onDirty(): void;
  signal?: AbortSignal;
  /** Resolves when the page can spare the main thread for the next heavy step (not while it is being scrolled). */
  ready?(): Promise<void>;
}

export interface Engine {
  /** Largest device pixel ratio a surface should use. */
  pixelRatio: number;
  /** Draws the scene into the canvas; false while its shader programs still compile (the poster stays up). */
  render(id: SceneId, progress: number, target: HTMLCanvasElement): boolean;
  dispose(): void;
}

/**
 * Gives the main thread back between the steps of building the scenes, so
 * entering See It First never runs one long task (§1.10: no task over 50 ms
 * while scrolling); `scheduler.yield` where the browser has it.
 */
function yieldToMain(): Promise<void> {
  const scheduler = (
    globalThis as { scheduler?: { yield?: () => Promise<void> } }
  ).scheduler;
  if (scheduler?.yield) return scheduler.yield();
  return new Promise((done) => setTimeout(done, 0));
}

export async function createEngine(options: EngineOptions): Promise<Engine> {
  const { assets, lite } = options;
  // between the steps of the build the page gets its main thread back, and a page being scrolled keeps it
  const pause = async () => {
    await yieldToMain();
    await options.ready?.();
  };
  const renderer = new WebGLRenderer({
    antialias: true,
    alpha: true,
    powerPreference: "high-performance",
  });
  // reading a program's log waits for its compile: in production the
  // parallel compile runs unchecked, so no frame blocks on it
  renderer.debug.checkShaderErrors = process.env.NODE_ENV !== "production";
  renderer.setPixelRatio(1);
  renderer.outputColorSpace = SRGBColorSpace;
  renderer.toneMapping = ACESFilmicToneMapping;
  renderer.shadowMap.enabled = true;
  renderer.localClippingEnabled = true;
  renderer.setClearColor(0x000000, 0);

  const resolution = new Vector2(1, 1);
  let envTexture: Texture | null = null;
  const scenes: Partial<Record<SceneId, LandingScene>> = {};
  const disposeAll = () => {
    Object.values(scenes).forEach((s) => s?.dispose());
    envTexture?.dispose();
    renderer.dispose();
    renderer.forceContextLoss();
  };

  let body: Awaited<ReturnType<typeof loadBody>> | null = null;
  let man: Awaited<ReturnType<typeof loadBody>> | null = null;
  let garment: Awaited<ReturnType<typeof createGarment>> | null = null;
  try {
    const [hdri, loaded, loadedMan] = await Promise.all([
      loadHdri(assets.hdri, options.signal, options.ready),
      loadBody(assets.model, options.signal, options.ready),
      loadBody(assets.modelMan, options.signal, options.ready),
    ]);
    body = loaded;
    man = loadedMan;
    await pause();
    hdri.mapping = EquirectangularReflectionMapping;
    const pmrem = new PMREMGenerator(renderer);
    const target = pmrem.fromEquirectangular(hdri);
    envTexture = target.texture;
    hdri.dispose();
    pmrem.dispose();
    await pause();
    garment = await createGarment({
      fabricUrl: assets.fabric,
      sketchUrl: assets.garmentSketch,
      modelUrl: assets.garmentModel,
      motionUrl: assets.garmentMotion,
      signal: options.signal,
    });
    const kit: SceneKit = {
      renderer,
      resolution,
      env: envTexture,
      body,
      man,
      garment,
      lite,
      invalidate: options.onDirty,
      ready: pause,
      urls: {
        fabric: assets.fabric,
        photoFront: assets.photoFront,
        photoSide: assets.photoSide,
        manFront: assets.manFront,
        manSide: assets.manSide,
      },
    };
    await pause();
    scenes.body = await createBodyScene(kit);
    await pause();
    scenes.garment = createGarmentScene(kit);
    await pause();
  } catch (error) {
    disposeAll();
    throw error instanceof Error ? error : new Error(String(error));
  }

  let disposed = false;
  let activeId: SceneId | null = null;
  // A scene's programs compile in parallel (KHR_parallel_shader_compile)
  // before its first frame, instead of inside one blocking first render.
  const ready = new Set<SceneId>();
  const compiling = new Set<SceneId>();
  let size = new Vector2(0, 0);
  const themeCache = new WeakMap<Element, { key: string; theme: SceneTheme }>();
  const themeFor = (element: HTMLElement): SceneTheme => {
    const scope = element.closest(".landing") ?? element;
    const key = `${document.documentElement.dataset.theme ?? ""}|${
      matchMedia("(prefers-color-scheme: dark)").matches
    }`;
    const cached = themeCache.get(scope);
    if (cached && cached.key === key) return cached.theme;
    const theme = readTheme(scope);
    themeCache.set(scope, { key, theme });
    return theme;
  };

  return {
    pixelRatio: lite ? 1.5 : 2,
    render(id, progress, target) {
      if (disposed) return false;
      const scene = scenes[id];
      const ctx = target.getContext("2d");
      if (!scene || !ctx || target.width < 2 || target.height < 2) return false;
      if (size.x !== target.width || size.y !== target.height) {
        renderer.setSize(target.width, target.height, false);
        size = new Vector2(target.width, target.height);
        resolution.set(target.width, target.height);
      }
      const theme = themeFor(target);
      renderer.toneMappingExposure = THEME_LOOK[theme.mode].exposure;
      if (activeId !== id) {
        scene.activate();
        activeId = id;
      }
      scene.update(progress, target.width / target.height, theme);
      if (!ready.has(id)) {
        if (!compiling.has(id)) {
          compiling.add(id);
          void renderer
            .compileAsync(scene.scene, scene.camera)
            .catch(() => undefined)
            .then(() => {
              compiling.delete(id);
              ready.add(id);
              if (!disposed) options.onDirty();
            });
        }
        return false;
      }
      renderer.render(scene.scene, scene.camera);
      ctx.clearRect(0, 0, target.width, target.height);
      ctx.drawImage(renderer.domElement, 0, 0);
      return true;
    },
    dispose() {
      if (disposed) return;
      disposed = true;
      body?.dispose();
      man?.dispose();
      garment?.dispose();
      disposeAll();
    },
  };
}
