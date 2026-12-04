import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const renderers: {
  domElement: HTMLCanvasElement;
  dispose: ReturnType<typeof vi.fn>;
  forceContextLoss: ReturnType<typeof vi.fn>;
}[] = [];
const loaderHook: {
  beforeGltf: () => void;
  decorate: (group: import("three").Group) => void;
  model: import("three").Group | null;
} = { beforeGltf: () => {}, decorate: () => {}, model: null };

vi.mock("three", async (importOriginal) => {
  const actual = await importOriginal<typeof import("three")>();
  class WebGLRenderer {
    domElement = document.createElement("canvas");
    shadowMap = { enabled: false, type: 0 };
    dispose = vi.fn();
    forceContextLoss = vi.fn();
    constructor() {
      renderers.push(this);
    }
    setPixelRatio() {}
    setSize() {}
    setClearColor() {}
    render() {}
  }
  class PMREMGenerator {
    fromEquirectangular() {
      return { texture: new actual.Texture(), dispose: vi.fn() };
    }
    dispose() {}
  }
  return { ...actual, WebGLRenderer, PMREMGenerator };
});
vi.mock("three/examples/jsm/loaders/GLTFLoader.js", async () => {
  const three = await import("three");
  return {
    GLTFLoader: class {
      load(_url: string, onLoad: (gltf: { scene: unknown }) => void) {
        loaderHook.beforeGltf();
        const scene = new three.Group();
        scene.add(
          new three.Mesh(
            new three.BoxGeometry(0.5, 1.7, 0.3),
            new three.MeshStandardMaterial(),
          ),
        );
        loaderHook.decorate(scene);
        loaderHook.model = scene;
        onLoad({ scene });
      }
    },
  };
});
vi.mock("three/examples/jsm/loaders/HDRLoader.js", async () => {
  const three = await import("three");
  return {
    HDRLoader: class {
      load(_url: string, onLoad: (texture: unknown) => void) {
        onLoad(new three.Texture());
      }
    },
  };
});

import {
  DirectionalLight,
  Mesh,
  MeshBasicMaterial,
  MeshStandardMaterial,
  ShadowMaterial,
  BoxGeometry,
  type Material,
  type MeshPhysicalMaterial,
  type Object3D,
} from "three";
import { createBodyScene, THEME_LOOK } from "./bodyScene";

const fetchMock = vi.fn();

function open(signal?: AbortSignal, onError?: (e: Error) => void) {
  const container = document.createElement("div");
  document.body.appendChild(container);
  const scene = createBodyScene({
    container,
    modelUrl: "/m.glb",
    hdriUrl: "/e.hdr",
    signal,
    onError,
  });
  return { container, scene };
}

describe("createBodyScene lifecycle", () => {
  beforeEach(() => {
    renderers.length = 0;
    loaderHook.beforeGltf = () => {};
    loaderHook.decorate = () => {};
    loaderHook.model = null;
    fetchMock.mockReset();
    fetchMock.mockImplementation(() =>
      Promise.resolve({
        ok: true,
        blob: () => Promise.resolve(new Blob(["x"])),
      }),
    );
    vi.stubGlobal("fetch", fetchMock);
    vi.stubGlobal(
      "ResizeObserver",
      class {
        observe() {}
        disconnect() {}
      },
    );
    URL.createObjectURL = vi.fn(() => "blob:model");
    URL.revokeObjectURL = vi.fn();
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    document.body.innerHTML = "";
  });

  it("lets vertical swipes scroll the page", async () => {
    const { scene } = open();
    const built = await scene;
    expect(renderers[0].domElement.style.touchAction).toBe("pan-y");
    built.dispose();
  });

  it("hands its abort signal to both downloads", async () => {
    const controller = new AbortController();
    const built = await open(controller.signal).scene;
    const signals = fetchMock.mock.calls.map(
      ([, init]) => (init as { signal?: AbortSignal }).signal,
    );
    expect(fetchMock.mock.calls.map(([url]) => url).sort()).toEqual([
      "/e.hdr",
      "/m.glb",
    ]);
    expect(signals).toEqual([controller.signal, controller.signal]);
    built.dispose();
  });

  it("stops downloading and releases the renderer when aborted mid-download", async () => {
    const controller = new AbortController();
    fetchMock.mockImplementation(
      (_url: string, init: { signal: AbortSignal }) =>
        new Promise((_resolve, reject) => {
          init.signal.addEventListener("abort", () =>
            reject(new DOMException("Aborted", "AbortError")),
          );
        }),
    );
    const { container, scene } = open(controller.signal);
    controller.abort();
    await expect(scene).rejects.toThrow(/closed before/);
    expect(renderers[0].dispose).toHaveBeenCalled();
    expect(container.querySelector("canvas")).toBeNull();
  });

  it("downloads nothing when the signal is already aborted", async () => {
    const controller = new AbortController();
    controller.abort();
    const { scene } = open(controller.signal);
    await expect(scene).rejects.toThrow(/closed before/);
    expect(fetchMock).not.toHaveBeenCalled();
  });

  it("does not build a scene when aborted as the downloads finish", async () => {
    const controller = new AbortController();
    loaderHook.beforeGltf = () => controller.abort();
    const { container, scene } = open(controller.signal);
    await expect(scene).rejects.toThrow(/closed before/);
    expect(renderers[0].dispose).toHaveBeenCalled();
    expect(container.querySelector("canvas")).toBeNull();
  });

  it("releases WebGL and reports when the context is lost", async () => {
    const onError = vi.fn();
    const { container, scene } = open(undefined, onError);
    await scene;
    const lost = new Event("webglcontextlost", { cancelable: true });
    renderers[0].domElement.dispatchEvent(lost);
    expect(lost.defaultPrevented).toBe(true);
    expect(renderers[0].dispose).toHaveBeenCalled();
    expect(renderers[0].forceContextLoss).toHaveBeenCalled();
    expect(container.querySelector("canvas")).toBeNull();
    expect(onError).toHaveBeenCalledWith(
      expect.objectContaining({ message: "WebGL context lost" }),
    );
  });
});

function stage() {
  const root = loaderHook.model?.parent as Object3D;
  const all: Object3D[] = [];
  root.traverse((o) => all.push(o));
  const meshes = all.filter((o): o is Mesh => (o as Mesh).isMesh);
  const material = (m: Mesh) => m.material as Material;
  return {
    floor: meshes.find((m) => material(m) instanceof ShadowMaterial)
      ?.material as ShadowMaterial,
    contact: meshes.find(
      (m) => material(m) instanceof MeshBasicMaterial && !m.castShadow,
    )?.material as MeshBasicMaterial,
    rim: all.find(
      (o): o is DirectionalLight =>
        (o as DirectionalLight).isDirectionalLight &&
        (o as DirectionalLight).color.getHex() === 0xdfe8ff,
    ),
  };
}

describe("createBodyScene look", () => {
  beforeEach(() => {
    renderers.length = 0;
    loaderHook.beforeGltf = () => {};
    loaderHook.decorate = () => {};
    loaderHook.model = null;
    fetchMock.mockReset();
    fetchMock.mockImplementation(() =>
      Promise.resolve({
        ok: true,
        blob: () => Promise.resolve(new Blob(["x"])),
      }),
    );
    vi.stubGlobal("fetch", fetchMock);
    vi.stubGlobal(
      "ResizeObserver",
      class {
        observe() {}
        disconnect() {}
      },
    );
    URL.createObjectURL = vi.fn(() => "blob:model");
    URL.revokeObjectURL = vi.fn();
  });

  afterEach(() => {
    vi.restoreAllMocks();
    vi.unstubAllGlobals();
    document.documentElement.removeAttribute("data-theme");
    document.body.innerHTML = "";
  });

  it("softens the hair edge with alpha-to-coverage only where the hair is alpha-cut", async () => {
    let cut: Mesh | undefined;
    let solid: Mesh | undefined;
    loaderHook.decorate = (group) => {
      cut = new Mesh(
        new BoxGeometry(0.1, 0.1, 0.1),
        new MeshStandardMaterial({ name: "hair", alphaTest: 0.4 }),
      );
      solid = new Mesh(
        new BoxGeometry(0.1, 0.1, 0.1),
        new MeshStandardMaterial({ name: "hair_lining" }),
      );
      group.add(cut, solid);
    };
    const built = await open().scene;
    expect((cut?.material as MeshPhysicalMaterial).alphaToCoverage).toBe(true);
    expect((solid?.material as MeshPhysicalMaterial).alphaToCoverage).toBe(
      false,
    );
    built.dispose();
  });

  it("reports the figure tone from the exported skin luminance", async () => {
    loaderHook.decorate = (group) => {
      group.userData = { apparule: { skin_luminance: 0.05 } };
    };
    const deep = await open().scene;
    expect(deep.tone).toBe("deep");
    deep.dispose();
    loaderHook.decorate = (group) => {
      group.userData = { apparule: { skin_luminance: 0.45 } };
    };
    const light = await open().scene;
    expect(light.tone).toBe("light");
    light.dispose();
  });

  it("lights the stage from the colour scheme and follows a theme switch", async () => {
    const style = vi.spyOn(window, "getComputedStyle");
    style.mockReturnValue({ colorScheme: "dark" } as CSSStyleDeclaration);
    loaderHook.decorate = (group) => {
      group.userData = { apparule: { skin_luminance: 0.45 } };
    };
    const built = await open().scene;
    let { floor, contact, rim } = stage();
    expect(floor.opacity).toBe(THEME_LOOK.dark.shadow);
    expect(contact.opacity).toBe(THEME_LOOK.dark.contact);
    expect(rim?.intensity).toBe(THEME_LOOK.dark.rim);
    style.mockReturnValue({ colorScheme: "light" } as CSSStyleDeclaration);
    document.documentElement.setAttribute("data-theme", "light");
    await new Promise((r) => setTimeout(r, 0));
    ({ floor, contact, rim } = stage());
    expect(floor.opacity).toBe(THEME_LOOK.light.shadow);
    expect(contact.opacity).toBe(THEME_LOOK.light.contact);
    expect(rim?.intensity).toBe(THEME_LOOK.light.rim);
    built.dispose();
  });

  it("keeps the rim off deep skin on a dark card", async () => {
    vi.spyOn(window, "getComputedStyle").mockReturnValue({
      colorScheme: "dark",
    } as CSSStyleDeclaration);
    loaderHook.decorate = (group) => {
      group.userData = { apparule: { skin_luminance: 0.05 } };
    };
    const built = await open().scene;
    expect(stage().rim?.intensity).toBe(THEME_LOOK.dark.rimDeep);
    built.dispose();
  });

  it("stops watching the theme once disposed", async () => {
    const style = vi.spyOn(window, "getComputedStyle");
    style.mockReturnValue({ colorScheme: "light" } as CSSStyleDeclaration);
    const built = await open().scene;
    const { floor } = stage();
    built.dispose();
    style.mockReturnValue({ colorScheme: "dark" } as CSSStyleDeclaration);
    document.documentElement.setAttribute("data-theme", "dark");
    await new Promise((r) => setTimeout(r, 0));
    expect(floor.opacity).toBe(THEME_LOOK.light.shadow);
  });
});
