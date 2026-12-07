// The architecture map in three.js: rounded glass blocks on soft stage plates, links as tubes carrying moving light.
// Loaded only when the card nears the viewport. Labels are HTML, so this module draws no text.
import {
  ACESFilmicToneMapping,
  AmbientLight,
  CanvasTexture,
  Color,
  CubicBezierCurve3,
  DirectionalLight,
  DoubleSide,
  Group,
  Mesh,
  MeshBasicMaterial,
  MeshPhysicalMaterial,
  MeshStandardMaterial,
  OrthographicCamera,
  PlaneGeometry,
  PMREMGenerator,
  Raycaster,
  Scene,
  ShaderMaterial,
  SRGBColorSpace,
  TubeGeometry,
  Vector2,
  Vector3,
  WebGLRenderer,
  type BufferGeometry,
  type Texture,
} from "three";
import { RoundedBoxGeometry } from "three/examples/jsm/geometries/RoundedBoxGeometry.js";
import { RoomEnvironment } from "three/examples/jsm/environments/RoomEnvironment.js";
import {
  BLOCK,
  FLOW,
  HEADROOM,
  LIFT_ON_HOVER,
  PLATE_H,
  elevation,
  flowPhase,
  orbit,
  placeLinks,
  type Layout,
  type PlacedLink,
} from "./layout";
import { NODES, type ArchNode, type GroupId, type LinkKind } from "./services";

export interface MapTheme {
  dark: boolean;
  raised: Color;
  surface: Color;
  line: Color;
  lineStrong: Color;
  text: Color;
  text2: Color;
  accent: Color;
  fits: Color;
}

/** Reads the landing tokens of the scope the card sits in; one text colour per element stays in the HTML. */
export function readMapTheme(scope: Element): MapTheme {
  const style = getComputedStyle(scope);
  const read = (name: string, fallback: string) =>
    new Color(style.getPropertyValue(name).trim() || fallback);
  const ground = read("--ln-ground", "#eef1f6");
  return {
    dark: ground.r + ground.g + ground.b < 1.2,
    raised: read("--ln-raised", "#f5f7fa"),
    surface: read("--ln-surface", "#ffffff"),
    line: read("--ln-line", "#dde2eb"),
    lineStrong: read("--ln-line-strong", "#b9c2d2"),
    text: read("--ln-text", "#1e2433"),
    text2: read("--ln-text-2", "#5a6478"),
    accent: read("--ln-accent", "#6d5be8"),
    fits: read("--ln-fits", "#1f7a4d"),
  };
}

export interface ScreenPoint {
  id: string;
  x: number;
  y: number;
  /** Width of the block on screen, px. */
  w: number;
}

export interface Projection {
  nodes: ScreenPoint[];
  groups: { id: GroupId; x: number; y: number }[];
}

export interface MapScene {
  resize(width: number, height: number): void;
  setLayout(layout: Layout): void;
  setTheme(theme: MapTheme): void;
  setHover(id: string | null): void;
  setMotion(on: boolean): void;
  setProgress(progress: number): void;
  /** Advances animation by `dt` seconds and draws. Returns true while something is still moving. */
  frame(seconds: number, dt: number): boolean;
  pick(x: number, y: number): string | null;
  project(): Projection;
  dispose(): void;
}

const FLOW_COLOR_KEY: Record<LinkKind, "accent" | "text" | "fits"> = {
  request: "accent",
  event: "text",
  data: "fits",
};

const LINK_VERTEX = /* glsl */ `
  varying vec2 vUv;
  void main() {
    vUv = uv;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

// A comet runs along the tube: sharp head, tail behind it, repeated every `uSpacing` world units.
const LINK_FRAGMENT = /* glsl */ `
  uniform vec3 uBase;
  uniform vec3 uPulse;
  uniform float uBaseAlpha;
  uniform float uLen;
  uniform float uSpacing;
  uniform float uPhase;
  uniform float uBoth;
  uniform float uMotion;
  uniform float uFade;
  varying vec2 vUv;
  float comet(float d) {
    return pow(1.0 - d, 3.2) * smoothstep(1.0, 0.94, d);
  }
  void main() {
    float along = vUv.x * uLen / uSpacing;
    float fwd = comet(fract(uPhase - along));
    float back = uBoth > 0.5 ? comet(fract(uPhase + along + 0.5)) : 0.0;
    float pulse = clamp(fwd + back, 0.0, 1.0) * uMotion;
    float edge = smoothstep(0.0, 0.04, vUv.x) * smoothstep(1.0, 0.96, vUv.x);
    vec3 rgb = mix(uBase, uPulse, pulse);
    float alpha = mix(uBaseAlpha, 1.0, pulse) * edge * uFade;
    gl_FragColor = vec4(rgb, alpha);
    #include <colorspace_fragment>
  }
`;

function softDisc(): CanvasTexture {
  const size = 128;
  const canvas = document.createElement("canvas");
  canvas.width = canvas.height = size;
  const ctx = canvas.getContext("2d")!;
  const g = ctx.createRadialGradient(
    size / 2,
    size / 2,
    0,
    size / 2,
    size / 2,
    size / 2,
  );
  g.addColorStop(0, "rgba(255,255,255,1)");
  g.addColorStop(0.55, "rgba(255,255,255,0.45)");
  g.addColorStop(1, "rgba(255,255,255,0)");
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, size, size);
  const texture = new CanvasTexture(canvas);
  texture.colorSpace = SRGBColorSpace;
  return texture;
}

interface BlockRef {
  node: ArchNode;
  group: Group;
  shell: Mesh;
  core: Mesh;
  shadow: Mesh;
  lift: number;
  liftTarget: number;
}

interface LinkRef {
  placed: PlacedLink;
  mesh: Mesh;
  material: ShaderMaterial;
}

function tintOf(theme: MapTheme, group: GroupId): Color {
  switch (group) {
    case "clients":
      return theme.text2.clone().lerp(theme.surface, theme.dark ? 0.2 : 0.4);
    case "gateway":
      return theme.accent.clone();
    case "workers":
      return theme.accent.clone().lerp(theme.surface, theme.dark ? 0.5 : 0.5);
    case "data":
      return theme.fits.clone();
    case "outside":
      return theme.lineStrong.clone();
  }
}

export function createMapScene(
  canvas: HTMLCanvasElement,
  options: { lite: boolean; motion: boolean },
): MapScene {
  const renderer = new WebGLRenderer({
    canvas,
    antialias: !options.lite,
    alpha: false,
    powerPreference: "high-performance",
  });
  renderer.outputColorSpace = SRGBColorSpace;
  renderer.toneMapping = ACESFilmicToneMapping;
  const maxRatio = options.lite ? 1.5 : 2;

  const scene = new Scene();
  const camera = new OrthographicCamera(-1, 1, 1, -1, 1, 600);
  const pmrem = new PMREMGenerator(renderer);
  const env: Texture = pmrem.fromScene(new RoomEnvironment(), 0.04).texture;
  scene.environment = env;
  const ambient = new AmbientLight(0xffffff, 0.35);
  const key = new DirectionalLight(0xffffff, 1.1);
  key.position.set(-6, 12, 9);
  scene.add(ambient, key);

  const disc = softDisc();
  const root = new Group();
  scene.add(root);

  let motion = options.motion;
  let theme: MapTheme | null = null;
  let layout: Layout | null = null;
  let blocks: BlockRef[] = [];
  let links: LinkRef[] = [];
  let plates: { mesh: Mesh; group: GroupId }[] = [];
  let disposables: (BufferGeometry | { dispose(): void })[] = [];
  let width = 1;
  let height = 1;
  let progress = 0.5;
  let hover: string | null = null;
  const raycaster = new Raycaster();
  const ndc = new Vector2();

  const clearRoot = () => {
    root.clear();
    disposables.forEach((d) => d.dispose());
    disposables = [];
    blocks = [];
    links = [];
    plates = [];
  };

  const track = <T extends { dispose(): void }>(item: T): T => {
    disposables.push(item);
    return item;
  };

  function build() {
    if (!layout || !theme) return;
    clearRoot();
    for (const plate of layout.plates) {
      const mesh = new Mesh(
        track(new RoundedBoxGeometry(plate.w, PLATE_H, plate.d, 3, 0.16)),
        track(new MeshStandardMaterial({ roughness: 0.92, metalness: 0 })),
      );
      mesh.position.set(plate.x, PLATE_H / 2 - 0.02, plate.z);
      root.add(mesh);
      plates.push({ mesh, group: plate.id });
    }

    const shellGeometry = track(
      new RoundedBoxGeometry(BLOCK.w, BLOCK.h, BLOCK.d, 4, 0.2),
    );
    const coreGeometry = track(
      new RoundedBoxGeometry(
        BLOCK.w - 0.4,
        BLOCK.h - 0.24,
        BLOCK.d - 0.4,
        3,
        0.12,
      ),
    );
    const shadowGeometry = track(
      new PlaneGeometry(BLOCK.w * 1.55, BLOCK.d * 1.7),
    );
    for (const node of NODES) {
      const spot = layout.nodes[node.id];
      const group = new Group();
      group.position.set(spot.x, PLATE_H, spot.z);
      const shell = new Mesh(
        shellGeometry,
        track(
          new MeshPhysicalMaterial({
            roughness: 0.1,
            metalness: 0,
            transparent: true,
            clearcoat: 1,
            clearcoatRoughness: 0.06,
            ior: 1.45,
            specularIntensity: 1,
            depthWrite: false,
            side: DoubleSide,
          }),
        ),
      );
      shell.position.y = BLOCK.h / 2;
      shell.renderOrder = 2;
      shell.userData.id = node.id;
      const core = new Mesh(
        coreGeometry,
        track(new MeshStandardMaterial({ roughness: 0.5, metalness: 0 })),
      );
      core.position.y = BLOCK.h / 2 - 0.02;
      group.add(core, shell);
      const shadow = new Mesh(
        shadowGeometry,
        track(
          new MeshBasicMaterial({
            map: disc,
            color: 0x000000,
            transparent: true,
            depthWrite: false,
          }),
        ),
      );
      shadow.rotation.x = -Math.PI / 2;
      shadow.position.set(spot.x, PLATE_H + 0.004, spot.z);
      shadow.renderOrder = 1;
      root.add(shadow, group);
      blocks.push({ node, group, shell, core, shadow, lift: 0, liftTarget: 0 });
    }

    for (const placed of placeLinks(layout)) {
      const [a, b, c, d] = placed.controls.map((p) => new Vector3(...p));
      const curve = new CubicBezierCurve3(a, b, c, d);
      const material = track(
        new ShaderMaterial({
          vertexShader: LINK_VERTEX,
          fragmentShader: LINK_FRAGMENT,
          transparent: true,
          depthWrite: false,
          uniforms: {
            uBase: { value: new Color() },
            uPulse: { value: new Color() },
            uBaseAlpha: { value: 0.55 },
            uLen: { value: placed.length },
            uSpacing: { value: FLOW.spacing },
            uPhase: { value: 0 },
            uBoth: { value: placed.link.both ? 1 : 0 },
            uMotion: { value: 1 },
            uFade: { value: 1 },
          },
        }),
      );
      const mesh = new Mesh(
        track(new TubeGeometry(curve, 56, 0.065, 6, false)),
        material,
      );
      mesh.renderOrder = 3;
      root.add(mesh);
      links.push({ placed, mesh, material });
    }
    applyTheme();
    fit();
  }

  function applyTheme() {
    if (!theme) return;
    renderer.setClearColor(theme.raised, 1);
    renderer.toneMappingExposure = theme.dark ? 1.1 : 1.0;
    scene.environmentIntensity = theme.dark ? 0.55 : 0.95;
    ambient.intensity = theme.dark ? 0.3 : 0.45;
    key.intensity = theme.dark ? 0.9 : 1.1;
    for (const { mesh, group } of plates) {
      const material = mesh.material as MeshStandardMaterial;
      const faint = group === "outside";
      material.color.copy(theme.surface);
      material.transparent = faint;
      material.opacity = faint ? 0.45 : 1;
    }
    for (const block of blocks) {
      const outside = block.node.external === true;
      const tint = tintOf(theme, block.node.group);
      const shell = block.shell.material as MeshPhysicalMaterial;
      shell.color.copy(tint).lerp(theme.surface, theme.dark ? 0.1 : 0.2);
      shell.opacity = outside ? 0.3 : 0.62;
      const core = block.core.material as MeshStandardMaterial;
      core.color.copy(tint).lerp(theme.surface, theme.dark ? 0.05 : 0.1);
      core.transparent = outside;
      core.opacity = outside ? 0.35 : 1;
      const shadow = block.shadow.material as MeshBasicMaterial;
      shadow.opacity = outside ? 0.08 : theme.dark ? 0.5 : 0.2;
    }
    for (const { placed, material } of links) {
      const outside = ["paystack", "stripe", "brevo", "fcm"].some(
        (id) => placed.link.from === id || placed.link.to === id,
      );
      material.uniforms.uBase.value.copy(theme.lineStrong);
      material.uniforms.uPulse.value.copy(
        theme[FLOW_COLOR_KEY[placed.link.kind]],
      );
      material.uniforms.uBaseAlpha.value = outside ? 0.35 : 0.6;
    }
  }

  // The stage plates, with a little headroom along the back edge for lifted blocks and arcs.
  const corners = (): Vector3[] => {
    if (!layout) return [];
    const { minX, maxX, minZ, maxZ } = layout.bounds;
    return [
      new Vector3(minX, 0, maxZ),
      new Vector3(maxX, 0, maxZ),
      new Vector3(minX, HEADROOM, minZ),
      new Vector3(maxX, HEADROOM, minZ),
    ];
  };

  const DISTANCE = 160;
  function place(azimuth: number, liftY: number) {
    const el = elevation(layout?.kind ?? "wide");
    camera.position.set(
      Math.sin(azimuth) * Math.cos(el) * DISTANCE,
      Math.sin(el) * DISTANCE + liftY,
      Math.cos(azimuth) * Math.cos(el) * DISTANCE,
    );
    camera.lookAt(0, 0.35, 0);
    camera.updateMatrixWorld();
  }

  // The smallest view that holds the whole layout through the whole orbit, centred.
  function fit() {
    if (!layout) return;
    const aspect = width / height;
    const swing = Math.abs(orbit(0, true, layout.kind).azimuth);
    let half = 0;
    let cx = 0;
    let cy = 0;
    for (const az of [-swing, 0, swing]) {
      place(az, 0);
      let minX = Infinity;
      let maxX = -Infinity;
      let minY = Infinity;
      let maxY = -Infinity;
      for (const p of corners()) {
        const v = p.clone().applyMatrix4(camera.matrixWorldInverse);
        minX = Math.min(minX, v.x);
        maxX = Math.max(maxX, v.x);
        minY = Math.min(minY, v.y);
        maxY = Math.max(maxY, v.y);
      }
      half = Math.max(
        half,
        (maxY - minY) / 2 / 0.94,
        (maxX - minX) / 2 / aspect / 0.96,
      );
      if (az === 0) {
        cx = (minX + maxX) / 2;
        cy = (minY + maxY) / 2;
      }
    }
    camera.left = cx - half * aspect;
    camera.right = cx + half * aspect;
    camera.top = cy + half;
    camera.bottom = cy - half;
    camera.updateProjectionMatrix();
  }

  function resize(w: number, h: number) {
    width = Math.max(2, w);
    height = Math.max(2, h);
    renderer.setPixelRatio(Math.min(window.devicePixelRatio || 1, maxRatio));
    renderer.setSize(width, height, false);
    fit();
  }

  function frame(seconds: number, dt: number): boolean {
    let moving = false;
    for (const block of blocks) {
      const delta = block.liftTarget - block.lift;
      if (Math.abs(delta) > 0.001) {
        block.lift = motion
          ? block.lift + delta * (1 - Math.exp(-dt / 0.07))
          : block.liftTarget;
        if (Math.abs(block.liftTarget - block.lift) < 0.001)
          block.lift = block.liftTarget;
        moving = moving || block.lift !== block.liftTarget;
      }
      block.group.position.y = PLATE_H + block.lift;
      const lifted = block.lift / LIFT_ON_HOVER;
      block.shadow.scale.setScalar(1 + lifted * 0.12);
      (block.shadow.material as MeshBasicMaterial).opacity =
        (theme?.dark ? 0.5 : 0.2) *
        (block.node.external ? 0.4 : 1) *
        (1 - lifted * 0.3);
    }
    const phase = flowPhase(progress, seconds, motion);
    for (const link of links) {
      link.material.uniforms.uPhase.value = phase;
      link.material.uniforms.uMotion.value = motion ? 1 : 0;
    }
    const swing = orbit(progress, motion, layout?.kind ?? "wide");
    place(swing.azimuth, swing.lift * 40);
    renderer.render(scene, camera);
    return moving;
  }

  function pick(x: number, y: number): string | null {
    ndc.set((x / width) * 2 - 1, -(y / height) * 2 + 1);
    raycaster.setFromCamera(ndc, camera);
    const hit = raycaster.intersectObjects(
      blocks.map((b) => b.shell),
      false,
    )[0];
    return hit ? (hit.object.userData.id as string) : null;
  }

  function project(): Projection {
    const at = (x: number, y: number, z: number) =>
      new Vector3(x, y, z).project(camera);
    const px = (v: Vector3) => ((v.x + 1) / 2) * width;
    const py = (v: Vector3) => ((1 - v.y) / 2) * height;
    const nodes = blocks.map((block) => {
      const { x, y, z } = block.group.position;
      const top = at(x, y + BLOCK.h, z);
      const left = at(x - BLOCK.w / 2, y + BLOCK.h, z);
      const right = at(x + BLOCK.w / 2, y + BLOCK.h, z);
      return {
        id: block.node.id,
        x: px(top),
        y: py(top),
        w: Math.abs(px(right) - px(left)),
      };
    });
    const groups = (layout?.plates ?? []).map((plate) => {
      const v = at(plate.x, PLATE_H, plate.z - plate.d / 2 + 0.45);
      return { id: plate.id, x: px(v), y: py(v) };
    });
    return { nodes, groups };
  }

  return {
    resize,
    setLayout(next) {
      layout = next;
      build();
    },
    setTheme(next) {
      theme = next;
      applyTheme();
    },
    setHover(id) {
      hover = id;
      for (const block of blocks)
        block.liftTarget = block.node.id === hover ? LIFT_ON_HOVER : 0;
      // The links of the block in focus stay lit; the rest recede.
      for (const { placed, material } of links) {
        const related =
          hover === null ||
          placed.link.from === hover ||
          placed.link.to === hover;
        material.uniforms.uFade.value = related ? 1 : 0.28;
      }
    },
    setMotion(on) {
      motion = on;
    },
    setProgress(next) {
      progress = next;
    },
    frame,
    pick,
    project,
    dispose() {
      clearRoot();
      disc.dispose();
      env.dispose();
      pmrem.dispose();
      renderer.dispose();
      renderer.forceContextLoss();
    },
  };
}
