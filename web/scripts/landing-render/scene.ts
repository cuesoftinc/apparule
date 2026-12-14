// Stills of the landing's own 3D (the chosen body in models/chosen.glb and the draped gown in models/garment-drape.glb),
// drawn with the landing engine's loaders, lighting and studio so a still is the model the live scenes draw.
// Driven by scripts/landing-render.mjs through window.renderStill(options).
import {
  ACESFilmicToneMapping,
  EquirectangularReflectionMapping,
  PMREMGenerator,
  PerspectiveCamera,
  Scene,
  SRGBColorSpace,
  WebGLRenderer,
} from "three";
import { THEME_LOOK, loadHdri } from "@/components/body-viewer/bodyScene";
import { loadBody } from "@/components/landing/scenes/body";
import { createGarment } from "@/components/landing/scenes/garment";
import {
  addStudio,
  fitDistance,
  type SceneTheme,
} from "@/components/landing/scenes/stage";
import { Color } from "three";

export interface StillOptions {
  width: number;
  height: number;
  theme: "light" | "dark";
  /** The gown on the body, or the body in its fitted tee and shorts. */
  dress: boolean;
  /** Degrees of turn from the front. */
  turn: number;
  /** Half the width and height of the box the camera fits, in metres. */
  halfW: number;
  halfH: number;
  /** Height the camera looks at, in metres. */
  centre: number;
  /** Which of the garment's three cloths (0 is the blue and orange print). */
  cloth: number;
  /** Transparent ground: no backdrop, no floor. */
  clear: boolean;
  /** The body alone on a clear ground (no floor, no shadow): the alpha the capture outline is traced from. */
  mask?: boolean;
  /** Pixels the view slides right (the figure moves left), to centre a side view whose body is not centred on its axis. */
  offsetX?: number;
}

const MODELS = "/landing/models";
const theme = (mode: "light" | "dark"): SceneTheme => ({
  mode,
  accent: new Color("#6d5be8"),
  ground: new Color(mode === "light" ? "#eef1f6" : "#101114"),
  surface: new Color("#ffffff"),
  raised: new Color("#f5f7fa"),
  line: new Color("#dde2eb"),
  text: new Color("#1e2433"),
});

const renderer = new WebGLRenderer({
  antialias: true,
  alpha: true,
  preserveDrawingBuffer: true,
  powerPreference: "high-performance",
});
renderer.setPixelRatio(1);
renderer.outputColorSpace = SRGBColorSpace;
renderer.toneMapping = ACESFilmicToneMapping;
renderer.shadowMap.enabled = true;
renderer.localClippingEnabled = true;
document.body.appendChild(renderer.domElement);

const ready = (async () => {
  const [hdri, body, garment] = await Promise.all([
    loadHdri(`${MODELS}/studio.hdr`),
    // MODEL picks the body file (default the landing's chosen body): every picture of a body is drawn from its own model file
    loadBody(
      new URLSearchParams(location.search).get("model") ??
        `${MODELS}/chosen.glb`,
    ),
    createGarment({
      fabricUrl: `${MODELS}/ankara-print.webp`,
      sketchUrl: `${MODELS}/garment-sketch.webp`,
      modelUrl: `${MODELS}/garment-drape.glb`,
      motionUrl: `${MODELS}/garment-motion.bin`,
    }),
  ]);
  // alpha-to-coverage needs the screen's multisampling: read back as a still it speckles the hair grey, so the
  // stills cut the hair cards at their alpha test instead and the hair is as dark as the app's viewer draws it
  body.root.traverse((o) => {
    const mesh = o as unknown as {
      material?: {
        name?: string;
        alphaToCoverage?: boolean;
        needsUpdate?: boolean;
      };
    };
    if (mesh.material?.name === "hair") {
      mesh.material.alphaToCoverage = false;
      mesh.material.needsUpdate = true;
    }
  });
  hdri.mapping = EquirectangularReflectionMapping;
  const env = new PMREMGenerator(renderer).fromEquirectangular(hdri).texture;
  return { body, garment, env };
})();

async function renderStill(o: StillOptions): Promise<string> {
  const { body, garment, env } = await ready;
  const scene = new Scene();
  scene.environment = env;
  scene.environmentIntensity = 1.0;
  const camera = new PerspectiveCamera(28, o.width / o.height, 0.05, 60);
  const studio = addStudio(scene, body.height, false);
  const look = theme(o.theme);
  studio.setTheme(look);
  if (o.clear || o.mask) scene.background = null;
  body.reset();
  body.clip.constant = 2;
  body.clothes.forEach((c) => (c.visible = !o.dress));
  scene.add(body.root);
  if (o.dress) {
    garment.setFabric(1);
    garment.setVariant(o.cloth, o.cloth, 0);
    garment.drape(1, 1);
    scene.add(garment.pivot);
  }
  scene.rotation.y = 0;
  body.root.rotation.y = (o.turn * Math.PI) / 180;
  garment.pivot.rotation.y = (o.turn * Math.PI) / 180;
  const distance = fitDistance(28, o.width / o.height, o.halfW, o.halfH);
  camera.position.set(0, o.centre + 0.04, distance);
  camera.lookAt(0, o.centre, 0);
  if (o.offsetX)
    camera.setViewOffset(o.width, o.height, o.offsetX, 0, o.width, o.height);
  else camera.clearViewOffset();
  camera.updateProjectionMatrix();
  renderer.setSize(o.width, o.height, false);
  renderer.toneMappingExposure = THEME_LOOK[o.theme].exposure;
  if (o.mask)
    scene.children.forEach((c) => {
      if (c !== body.root && (c as unknown as { isMesh?: boolean }).isMesh)
        c.visible = false;
    });
  renderer.setClearColor(0x000000, o.clear || o.mask ? 0 : 1);
  await renderer.compileAsync(scene, camera);
  for (let i = 0; i < 3; i += 1) renderer.render(scene, camera);
  const url = renderer.domElement.toDataURL("image/png");
  scene.remove(body.root);
  scene.remove(garment.pivot);
  studio.dispose();
  return url;
}

(window as unknown as { renderStill: typeof renderStill }).renderStill =
  renderStill;
(window as unknown as { stillReady: Promise<unknown> }).stillReady = ready;
