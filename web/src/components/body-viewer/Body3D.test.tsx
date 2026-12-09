import { beforeEach, describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";

const body = vi.hoisted(() => vi.fn());
vi.mock("@/models/repositories/vault-repo", () => ({
  vaultRepo: { body: () => body() },
}));
const viewer = vi.hoisted(() => vi.fn());
vi.mock("./BodyViewer", () => ({
  BodyViewer: (props: Record<string, unknown>) => {
    viewer(props);
    return <div data-testid="viewer" />;
  },
}));

import { Body3D, BODY_HDRI_URL } from "./Body3D";

beforeEach(() => {
  vi.clearAllMocks();
});

describe("Body3D", () => {
  it("shows a skeleton of the stage and its four chips while it loads", () => {
    body.mockReturnValue(new Promise(() => undefined));
    render(<Body3D />);
    expect(screen.getByTestId("body3d-loading")).toBeInTheDocument();
    expect(
      document.querySelectorAll('[data-testid="body3d-loading"] [data-kind]'),
    ).toHaveLength(5);
  });

  it("hands the fitted glb to the viewer with the drive props", async () => {
    body.mockResolvedValue({
      status: "ready",
      model_url: "https://signed/body.glb",
      key: "k",
      session_id: "s",
      measured_at: "2026-12-01T00:00:00Z",
    });
    render(<Body3D view="side" controls={false} stageClassName="h-full" />);
    expect(await screen.findByTestId("viewer")).toBeInTheDocument();
    expect(viewer).toHaveBeenCalledWith(
      expect.objectContaining({
        modelUrl: "https://signed/body.glb",
        hdriUrl: BODY_HDRI_URL,
        view: "side",
        controls: false,
        stageClassName: "h-full",
      }),
    );
  });

  it("with no measurements says so and offers the capture", async () => {
    body.mockResolvedValue({ status: "no_measurements" });
    const onMeasure = vi.fn();
    render(<Body3D onMeasure={onMeasure} />);
    expect(await screen.findByTestId("body3d-empty")).toHaveTextContent(
      "No 3D body yet",
    );
    fireEvent.click(screen.getByRole("button", { name: "Take Measurements" }));
    expect(onMeasure).toHaveBeenCalled();
  });

  it("on an error offers Retry, which reads again", async () => {
    body.mockRejectedValueOnce(new Error("down"));
    body.mockResolvedValueOnce({ status: "no_measurements" });
    render(<Body3D />);
    fireEvent.click(await screen.findByRole("button", { name: "Retry" }));
    expect(await screen.findByTestId("body3d-empty")).toBeInTheDocument();
    expect(body).toHaveBeenCalledTimes(2);
  });
});
