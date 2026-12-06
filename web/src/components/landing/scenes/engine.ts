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
import { createRunwayScene } from "./sceneRunway";
import type { SceneId } from "./scene-math";
import {
  readTheme,
  type LandingScene,
  type SceneKit,
  type SceneTheme,
} from "./stage";

export interface EngineAssets {
  model: string;
  hdri: string;
  fabric: string;
  photoFront: string;
  photoSide: string;
}

export interface EngineOptions {
  assets: EngineAssets;
  /** Phones: fewer vertices, smaller shadow maps, lower pixel ratio. */
  lite: boolean;
  /** A scene has new content (a video frame) and needs drawing. */
  onDirty(): void;
  signal?: AbortSignal;
}

export interface Engine {
  /** Largest device pixel ratio a surface should use. */
  pixelRatio: number;
  render(id: SceneId, progress: number, target: HTMLCanvasElement): void;
  dispose(): void;
}

export async function createEngine(options: EngineOptions): Promise<Engine> {
  const { assets, lite } = options;
  const renderer = new WebGLRenderer({
    antialias: !lite,
    alpha: true,
    powerPreference: "high-performance",
  });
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
  let garment: Awaited<ReturnType<typeof createGarment>> | null = null;
  try {
    const [hdri, loaded] = await Promise.all([
      loadHdri(assets.hdri, options.signal),
      loadBody(assets.model, options.signal),
    ]);
    body = loaded;
    hdri.mapping = EquirectangularReflectionMapping;
    const pmrem = new PMREMGenerator(renderer);
    const target = pmrem.fromEquirectangular(hdri);
    envTexture = target.texture;
    hdri.dispose();
    pmrem.dispose();
    garment = await createGarment({
      body,
      fabricUrl: assets.fabric,
      lite,
    });
    const kit: SceneKit = {
      renderer,
      resolution,
      env: envTexture,
      body,
      garment,
      lite,
      invalidate: options.onDirty,
      urls: {
        fabric: assets.fabric,
        photoFront: assets.photoFront,
        photoSide: assets.photoSide,
      },
    };
    scenes.body = await createBodyScene(kit);
    scenes.garment = createGarmentScene(kit);
    scenes.runway = createRunwayScene(kit);
  } catch (error) {
    disposeAll();
    throw error instanceof Error ? error : new Error(String(error));
  }

  let disposed = false;
  let activeId: SceneId | null = null;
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
      if (disposed) return;
      const scene = scenes[id];
      const ctx = target.getContext("2d");
      if (!scene || !ctx || target.width < 2 || target.height < 2) return;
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
      renderer.render(scene.scene, scene.camera);
      ctx.clearRect(0, 0, target.width, target.height);
      ctx.drawImage(renderer.domElement, 0, 0);
    },
    dispose() {
      if (disposed) return;
      disposed = true;
      body?.dispose();
      garment?.dispose();
      disposeAll();
    },
  };
}
