import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, waitFor } from "@testing-library/react";

const scene = {
  tone: "deep" as const,
  setView: vi.fn(),
  setRings: vi.fn(),
  setGarmentLook: vi.fn(),
  hasRings: vi.fn(() => false),
  dispose: vi.fn(),
};
const createBodyScene = vi.fn();
vi.mock("./bodyScene", () => ({
  createBodyScene: (...a: unknown[]) => createBodyScene(...a),
}));
vi.mock("./webgl", () => ({ webglAvailable: () => true }));

import BodyViewerCanvas from "./BodyViewerCanvas";

const LOOK = {
  colour: "#ff0000",
  roughness: 0.4,
  sheen: 0.5,
  sheenRoughness: 0.5,
  normalScale: 1,
};

describe("BodyViewerCanvas garment", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    createBodyScene.mockResolvedValue(scene);
  });

  it("builds the scene with the look and retints live without a reload", async () => {
    const { rerender } = render(
      <BodyViewerCanvas modelUrl="/m.glb" hdriUrl="/e.hdr" garment={LOOK} />,
    );
    await waitFor(() =>
      expect(scene.setGarmentLook).toHaveBeenCalledWith(LOOK),
    );
    expect(createBodyScene.mock.calls[0]![0].garment).toEqual(LOOK);
    const next = { ...LOOK, colour: "#00ff00" };
    rerender(
      <BodyViewerCanvas modelUrl="/m.glb" hdriUrl="/e.hdr" garment={next} />,
    );
    await waitFor(() =>
      expect(scene.setGarmentLook).toHaveBeenLastCalledWith(next),
    );
    expect(createBodyScene).toHaveBeenCalledTimes(1);
  });
});
