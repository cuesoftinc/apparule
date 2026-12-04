import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const renderers: {
  domElement: HTMLCanvasElement;
  dispose: ReturnType<typeof vi.fn>;
  forceContextLoss: ReturnType<typeof vi.fn>;
}[] = [];
const loaderHook = { beforeGltf: () => {} };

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

import { createBodyScene } from "./bodyScene";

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
