import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import {
  act,
  fireEvent,
  render,
  screen,
  waitFor,
} from "@testing-library/react";

const body = vi.hoisted(() => vi.fn());
const setBodyLook = vi.hoisted(() => vi.fn());
vi.mock("@/models/repositories/vault-repo", () => ({
  vaultRepo: {
    body: () => body(),
    setBodyLook: (c: unknown) => setBodyLook(c),
  },
}));
const viewer = vi.hoisted(() => vi.fn());
vi.mock("./BodyViewer", () => ({
  BodyViewer: (props: Record<string, unknown>) => {
    viewer(props);
    return <div data-testid="viewer" />;
  },
}));

import { Body3D, BODY_HDRI_URL } from "./Body3D";

const LOOK = {
  hair: "bob",
  hair_colour: "black",
  skin_tone: "medium",
  skin_tone_chosen: false,
};

beforeEach(() => {
  vi.clearAllMocks();
  body.mockReset();
});
afterEach(() => {
  vi.useRealTimers();
});

describe("Body3D", () => {
  it("hands the fitted glb to the viewer with the drive props", async () => {
    body.mockResolvedValue({
      status: "ready",
      model_url: "https://signed/body.glb",
      key: "k",
      session_id: "s",
      measured_at: "2026-12-01T00:00:00Z",
      sex: "women",
      look: LOOK,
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
    body.mockResolvedValue({
      status: "no_measurements",
      sex: "neutral",
      look: LOOK,
    });
    const onMeasure = vi.fn();
    render(<Body3D onMeasure={onMeasure} />);
    expect(await screen.findByTestId("body3d-empty")).toHaveTextContent(
      "No 3D body yet",
    );
    fireEvent.click(screen.getByRole("button", { name: "Take Measurements" }));
    expect(onMeasure).toHaveBeenCalled();
  });

  it("on an error offers Try Again, which reads again", async () => {
    body.mockRejectedValueOnce(new Error("down"));
    body.mockResolvedValueOnce({ status: "no_measurements" });
    render(<Body3D />);
    fireEvent.click(await screen.findByRole("button", { name: "Try Again" }));
    expect(await screen.findByTestId("body3d-empty")).toBeInTheDocument();
    expect(body).toHaveBeenCalledTimes(2);
  });

  it("draws no look picker unless the panel asks for one", async () => {
    body.mockResolvedValue({
      status: "ready",
      model_url: "https://signed/body.glb",
      key: "k",
      session_id: "s",
      measured_at: "2026-12-01T00:00:00Z",
      sex: "men",
      look: LOOK,
    });
    render(<Body3D />);
    await screen.findByTestId("viewer");
    expect(screen.queryByTestId("body-look")).not.toBeInTheDocument();
  });

  it("a choice in the picker is saved, then the body is read again and shown with it", async () => {
    const ready = (look: typeof LOOK, key: string) => ({
      status: "ready",
      model_url: `https://signed/${key}.glb`,
      key,
      session_id: "s",
      measured_at: "2026-12-01T00:00:00Z",
      sex: "men",
      look,
    });
    body.mockResolvedValueOnce(ready(LOOK, "k1"));
    body.mockResolvedValueOnce(
      ready(
        { ...LOOK, hair: "fade", skin_tone: "deep", skin_tone_chosen: true },
        "k2",
      ),
    );
    setBodyLook.mockResolvedValue({});
    render(<Body3D lookPicker />);
    expect(await screen.findByTestId("skin-ask")).toBeInTheDocument();
    fireEvent.click(screen.getByRole("button", { name: "Fade" }));
    expect(setBodyLook).toHaveBeenCalledWith({ hair: "fade" });
    await waitFor(() =>
      expect(viewer).toHaveBeenLastCalledWith(
        expect.objectContaining({ modelUrl: "https://signed/k2.glb" }),
      ),
    );
    expect(screen.queryByTestId("skin-ask")).not.toBeInTheDocument();
    expect(screen.getByRole("button", { name: "Fade" })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
  });

  it("says so when a choice could not be saved, and keeps the body it has", async () => {
    body.mockResolvedValue({
      status: "ready",
      model_url: "https://signed/body.glb",
      key: "k",
      session_id: "s",
      measured_at: "2026-12-01T00:00:00Z",
      sex: "women",
      look: LOOK,
    });
    setBodyLook.mockRejectedValue(new Error("down"));
    render(<Body3D lookPicker />);
    fireEvent.click(await screen.findByRole("button", { name: "Locs" }));
    expect(await screen.findByText(/could not be saved/)).toBeInTheDocument();
    expect(screen.getByTestId("viewer")).toBeInTheDocument();
  });

  it("says it is building the body, asks again with a growing pause and swaps the body in when it is ready", async () => {
    vi.useFakeTimers();
    const building = {
      status: "building",
      key: "k",
      session_id: "s",
      measured_at: "2026-12-01T00:00:00Z",
      sex: "women",
      look: LOOK,
    };
    body.mockResolvedValueOnce(building).mockResolvedValueOnce(building);
    body.mockResolvedValue({
      ...building,
      status: "ready",
      model_url: "https://signed/body.glb",
    });
    render(<Body3D />);
    await act(() => vi.advanceTimersByTimeAsync(0));
    expect(screen.getByText("Building your 3D body")).toBeInTheDocument();
    expect(body).toHaveBeenCalledTimes(1);
    await act(() => vi.advanceTimersByTimeAsync(2000));
    expect(body).toHaveBeenCalledTimes(2);
    await act(() => vi.advanceTimersByTimeAsync(3000));
    expect(body).toHaveBeenCalledTimes(3);
    expect(screen.getByTestId("viewer")).toBeInTheDocument();
  });

  it("a body still building after two minutes stops waiting and offers Try Again", async () => {
    vi.useFakeTimers();
    body.mockResolvedValue({ status: "building" });
    render(<Body3D />);
    await act(() => vi.advanceTimersByTimeAsync(150_000));
    expect(screen.queryByTestId("body3d-loading")).not.toBeInTheDocument();
    expect(screen.getByTestId("body3d-error")).toHaveTextContent(
      "Taking Longer Than Usual",
    );
    const calls = body.mock.calls.length;
    fireEvent.click(screen.getByRole("button", { name: "Try Again" }));
    await act(() => vi.advanceTimersByTimeAsync(0));
    expect(body.mock.calls.length).toBe(calls + 1);
  });

  it("a failed build offers Try Again, which reads again", async () => {
    body.mockResolvedValueOnce({ status: "failed", reason: "unavailable" });
    body.mockResolvedValueOnce({ status: "no_measurements" });
    render(<Body3D />);
    fireEvent.click(await screen.findByRole("button", { name: "Try Again" }));
    expect(await screen.findByTestId("body3d-empty")).toBeInTheDocument();
  });
});
