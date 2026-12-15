import { describe, expect, it, vi } from "vitest";
import { render } from "@testing-library/react";

const viewer = vi.hoisted(() => vi.fn());
vi.mock("@/components/body-viewer/BodyViewer", () => ({
  BodyViewer: (props: Record<string, unknown>) => {
    viewer(props);
    return <div data-testid="viewer" />;
  },
}));

import { BODY_HDRI_URL } from "@/components/body-viewer/bodyLighting";
import { TryOnBodyStage } from "./TryOnBodyStage";

const LOOK = {
  colour: "#aabbcc",
  roughness: 0.5,
  sheen: 0.1,
  sheenRoughness: 0.2,
  normalScale: 1,
};

describe("TryOnBodyStage (the one seam to the 3D viewer)", () => {
  it("mounts the viewer with the glb, the studio light and the garment look", () => {
    viewer.mockClear();
    render(<TryOnBodyStage glbUrl="/fit.glb" garment={LOOK} />);
    expect(viewer).toHaveBeenCalledWith(
      expect.objectContaining({
        modelUrl: "/fit.glb",
        hdriUrl: BODY_HDRI_URL,
        garment: LOOK,
      }),
    );
  });

  it("hands the viewer the same garment object while its values do not change", () => {
    viewer.mockClear();
    const { rerender } = render(
      <TryOnBodyStage glbUrl="/fit.glb" garment={{ ...LOOK }} />,
    );
    rerender(<TryOnBodyStage glbUrl="/fit.glb" garment={{ ...LOOK }} />);
    const seen = viewer.mock.calls.map((c) => c[0].garment);
    expect(new Set(seen).size).toBe(1);
    rerender(
      <TryOnBodyStage
        glbUrl="/fit.glb"
        garment={{ ...LOOK, colour: "#000000" }}
      />,
    );
    expect(viewer.mock.calls.at(-1)![0].garment.colour).toBe("#000000");
  });
});
