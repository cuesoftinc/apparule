import { beforeEach, describe, expect, it, vi } from "vitest";
import { render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

const scene = { setView: vi.fn(), setRings: vi.fn(), dispose: vi.fn() };
const createBodyScene = vi.fn();
const webglAvailable = vi.fn();

vi.mock("./bodyScene", () => ({
  createBodyScene: (...a: unknown[]) => createBodyScene(...a),
}));
vi.mock("./webgl", () => ({ webglAvailable: () => webglAvailable() }));

import BodyViewerCanvas from "./BodyViewerCanvas";

const props = { modelUrl: "/m.glb", hdriUrl: "/e.hdr" };

describe("BodyViewerCanvas", () => {
  beforeEach(() => {
    vi.clearAllMocks();
    webglAvailable.mockReturnValue(true);
    createBodyScene.mockResolvedValue(scene);
  });

  it("falls back to the static picture without WebGL", async () => {
    webglAvailable.mockReturnValue(false);
    render(<BodyViewerCanvas {...props} fallbackSrc="/poster.png" />);
    expect(await screen.findByRole("status")).toHaveTextContent(/WebGL/);
    expect(screen.getByAltText("Body model preview")).toHaveAttribute(
      "src",
      "/poster.png",
    );
    expect(createBodyScene).not.toHaveBeenCalled();
  });

  it("falls back when the model fails to load", async () => {
    createBodyScene.mockRejectedValue(new Error("Model failed: /m.glb"));
    render(<BodyViewerCanvas {...props} />);
    expect(await screen.findByRole("status")).toHaveTextContent(
      "Model failed: /m.glb",
    );
  });

  it("switches presets and toggles the rings once ready", async () => {
    render(<BodyViewerCanvas {...props} />);
    const side = screen.getByRole("button", { name: "Side" });
    expect(side).toBeDisabled();
    await waitFor(() => expect(side).toBeEnabled());
    await userEvent.click(side);
    expect(scene.setView).toHaveBeenCalledWith("side");
    expect(side).toHaveAttribute("aria-pressed", "true");
    await userEvent.click(
      screen.getByRole("button", { name: "Measurement rings" }),
    );
    expect(scene.setRings).toHaveBeenCalledWith(true);
  });

  it("disposes the scene on unmount", async () => {
    const { unmount } = render(<BodyViewerCanvas {...props} />);
    await waitFor(() =>
      expect(screen.getByRole("button", { name: "Front" })).toBeEnabled(),
    );
    unmount();
    expect(scene.dispose).toHaveBeenCalledOnce();
  });
});
