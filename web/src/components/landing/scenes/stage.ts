// Shared parts of the three scenes: theme colours, studio lighting with a
// soft floor, camera framing and the shape every scene follows.
import {
  CircleGeometry,
  CanvasTexture,
  Color,
  DirectionalLight,
  Material,
  Mesh,
  MeshBasicMaterial,
  PerspectiveCamera,
  Scene,
  ShadowMaterial,
  SRGBColorSpace,
  Texture,
  Vector2,
  WebGLRenderer,
} from "three";
import {
  THEME_LOOK,
  contactTexture,
  sceneTheme,
  type SceneTheme as Mode,
} from "@/components/body-viewer/bodyScene";
import type { Body } from "./body";
import type { Garment } from "./garment";

export interface SceneTheme {
  mode: Mode;
  accent: Color;
  ground: Color;
  surface: Color;
  raised: Color;
  line: Color;
  text: Color;
}

export function readTheme(element: Element): SceneTheme {
  const style = getComputedStyle(element);
  const read = (name: string, fallback: string) =>
    new Color(style.getPropertyValue(name).trim() || fallback);
  return {
    mode: sceneTheme(element),
    accent: read("--ln-accent", "#6d5be8"),
    ground: read("--ln-ground", "#eef1f6"),
    surface: read("--ln-surface", "#ffffff"),
    raised: read("--ln-raised", "#f5f7fa"),
    line: read("--ln-line", "#dde2eb"),
    text: read("--ln-text", "#1e2433"),
  };
}

export interface SceneKit {
  renderer: WebGLRenderer;
  /** Drawing-buffer size in pixels, read by the fat lines. */
  resolution: Vector2;
  env: Texture;
  body: Body;
  /** The male model standing beside the woman in the body scene. */
  man: Body;
  garment: Garment;
  lite: boolean;
  /** Asks the page to draw the scene again (a video frame arrived). */
  invalidate(): void;
  /** Resolves when the page can spare the main thread for the next heavy step. */
  ready(): Promise<void>;
  urls: {
    fabric: string;
    photoFront: string;
    photoSide: string;
    manFront: string;
    manSide: string;
  };
}

export interface LandingScene {
  scene: Scene;
  camera: PerspectiveCamera;
  /** Takes the shared body into this scene. */
  activate(): void;
  update(progress: number, aspect: number, theme: SceneTheme): void;
  dispose(): void;
}

/** Distance at which a box of half-size `halfW` x `halfH` fits the view. */
export function fitDistance(
  fovDeg: number,
  aspect: number,
  halfW: number,
  halfH: number,
): number {
  const tan = Math.tan((fovDeg * Math.PI) / 360);
  return Math.max(halfH / tan, halfW / (tan * aspect));
}

// Soft grey studio backdrop: a radial gradient painted once per theme.
const BACKDROP = {
  light: ["#cbcbce", "#b9b9bd"],
  dark: ["#3a3b42", "#212227"],
} as const;

function backdropTexture(mode: Mode): CanvasTexture {
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = 256;
  const ctx = canvas.getContext("2d");
  if (ctx) {
    const [inner, outer] = BACKDROP[mode];
    const g = ctx.createRadialGradient(128, 112, 10, 128, 128, 190);
    g.addColorStop(0, inner);
    g.addColorStop(1, outer);
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, 256, 256);
  }
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  return texture;
}

export interface Studio {
  key: DirectionalLight;
  rim: DirectionalLight;
  floor: Mesh;
  contact: Mesh;
  setTheme(theme: SceneTheme): void;
  dispose(): void;
}

// The body viewer's key and rim light with a shadow-catcher floor, theme by theme.
export function addStudio(
  scene: Scene,
  height: number,
  lite: boolean,
  radius = 1.1,
): Studio {
  const floor = new Mesh(
    new CircleGeometry(height * radius, 64),
    new ShadowMaterial({ opacity: THEME_LOOK.light.shadow }),
  );
  floor.rotation.x = -Math.PI / 2;
  floor.receiveShadow = true;
  scene.add(floor);
  const contact = new Mesh(
    new CircleGeometry(height * 0.3, 48),
    new MeshBasicMaterial({
      map: contactTexture(),
      color: 0x000000,
      transparent: true,
      opacity: THEME_LOOK.light.contact,
      depthWrite: false,
    }),
  );
  contact.rotation.x = -Math.PI / 2;
  contact.scale.set(1.25, 0.7, 1);
  contact.position.y = 0.002;
  scene.add(contact);

  const key = new DirectionalLight(0xfff2e6, 1.6);
  key.position.set(height * 0.25, height * 2.8, height * 0.9);
  key.castShadow = true;
  key.shadow.mapSize.set(lite ? 1024 : 2048, lite ? 1024 : 2048);
  key.shadow.radius = 8;
  key.shadow.bias = -0.0004;
  key.shadow.normalBias = 0.01;
  const s = height * 0.75;
  Object.assign(key.shadow.camera, {
    left: -s,
    right: s,
    top: s,
    bottom: -s,
    near: 0.1,
    far: height * 6,
  });
  key.target.position.set(0, height * 0.5, 0);
  scene.add(key, key.target);

  const rim = new DirectionalLight(0xdfe8ff, THEME_LOOK.light.rim);
  rim.position.set(-height * 1.4, height * 1.5, -height * 1.6);
  rim.target.position.set(0, height * 0.5, 0);
  scene.add(rim, rim.target);

  const backdrops = {
    light: backdropTexture("light"),
    dark: backdropTexture("dark"),
  };
  return {
    key,
    rim,
    floor,
    contact,
    setTheme(theme) {
      scene.background = backdrops[theme.mode];
      const look = THEME_LOOK[theme.mode];
      (floor.material as ShadowMaterial).opacity = look.shadow;
      (contact.material as MeshBasicMaterial).opacity = look.contact;
      rim.intensity = look.rim;
    },
    dispose() {
      floor.geometry.dispose();
      (floor.material as Material).dispose();
      contact.geometry.dispose();
      const m = contact.material as MeshBasicMaterial;
      m.map?.dispose();
      m.dispose();
      key.shadow.map?.dispose();
      backdrops.light.dispose();
      backdrops.dark.dispose();
    },
  };
}
