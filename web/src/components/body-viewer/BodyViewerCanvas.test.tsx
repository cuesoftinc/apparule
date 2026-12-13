import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, render, screen, waitFor } from "@testing-library/react";
import userEvent from "@testing-library/user-event";

const scene = {
  tone: "deep" as "deep" | "light",
  setView: vi.fn(),
  setRings: vi.fn(),
  hasRings: vi.fn(),
  dispose: vi.fn(),
};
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
    scene.hasRings.mockReturnValue(true);
    scene.tone = "deep";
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
      "Couldn’t Show Your 3D Body",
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
      screen.getByRole("button", { name: "Measurement Rings" }),
    );
    expect(scene.setRings).toHaveBeenCalledWith(true);
  });

  it("hides the rings toggle when the model has no ring nodes", async () => {
    scene.hasRings.mockReturnValue(false);
    render(<BodyViewerCanvas {...props} />);
    await waitFor(() =>
      expect(screen.getByRole("button", { name: "Front" })).toBeEnabled(),
    );
    expect(
      screen.queryByRole("button", { name: "Measurement Rings" }),
    ).not.toBeInTheDocument();
  });

  it("offers a retry after a failure", async () => {
    createBodyScene.mockRejectedValueOnce(new Error("Model failed: /m.glb"));
    render(<BodyViewerCanvas {...props} />);
    await userEvent.click(
      await screen.findByRole("button", { name: "Try Again" }),
    );
    await waitFor(() =>
      expect(screen.getByRole("button", { name: "Front" })).toBeEnabled(),
    );
    expect(createBodyScene).toHaveBeenCalledTimes(2);
  });

  it("disables the chips while a new model loads", async () => {
    const { rerender } = render(<BodyViewerCanvas {...props} />);
    const front = screen.getByRole("button", { name: "Front" });
    await waitFor(() => expect(front).toBeEnabled());
    createBodyScene.mockReturnValue(new Promise(() => {}));
    rerender(<BodyViewerCanvas {...props} modelUrl="/other.glb" />);
    expect(front).toBeDisabled();
    expect(scene.dispose).toHaveBeenCalledOnce();
  });

  it("releases the scene and shows the fallback when the context is lost", async () => {
    render(<BodyViewerCanvas {...props} />);
    await waitFor(() =>
      expect(screen.getByRole("button", { name: "Front" })).toBeEnabled(),
    );
    const { onError } = createBodyScene.mock.calls[0][0] as {
      onError: (e: Error) => void;
    };
    act(() => onError(new Error("WebGL context lost")));
    expect(await screen.findByRole("status")).toHaveTextContent(
      "Couldn’t Show Your 3D Body",
    );
    expect(scene.dispose).toHaveBeenCalledOnce();
  });

  it("disposes the scene on unmount", async () => {
    const { unmount } = render(<BodyViewerCanvas {...props} />);
    await waitFor(() =>
      expect(screen.getByRole("button", { name: "Front" })).toBeEnabled(),
    );
    unmount();
    expect(scene.dispose).toHaveBeenCalledOnce();
  });

  it("Reset View turns the body back to the front", async () => {
    render(<BodyViewerCanvas {...props} initialView="side" />);
    await screen.findByRole("button", { name: "Reset View" });
    await waitFor(() =>
      expect(screen.getByRole("button", { name: "Reset View" })).toBeEnabled(),
    );
    await userEvent.click(screen.getByRole("button", { name: "Reset View" }));
    expect(scene.setView).toHaveBeenLastCalledWith("front");
  });

  it("a driven view turns the body, and without controls one Reset button stays", async () => {
    const { rerender } = render(
      <BodyViewerCanvas {...props} view="front" controls={false} />,
    );
    await screen.findByRole("button", { name: "Reset view" });
    rerender(<BodyViewerCanvas {...props} view="back" controls={false} />);
    expect(scene.setView).toHaveBeenCalledWith("back");
  });
});
