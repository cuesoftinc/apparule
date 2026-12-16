import { beforeEach, describe, expect, it, vi } from "vitest";
import { act, renderHook, waitFor } from "@testing-library/react";
import { ApiError } from "@/lib/api";
import type { RenderAnswer, TryOnLook } from "@/models";

const repo = vi.hoisted(() => ({
  render: vi.fn(),
  look: vi.fn(),
  deleteRender: vi.fn(),
  setConsent: vi.fn(),
}));
vi.mock("@/models/repositories/try-on-repo", async (orig) => ({
  ...(await orig<typeof import("@/models/repositories/try-on-repo")>()),
  tryOnRepo: repo,
}));

import { parseLook } from "@/models/repositories/try-on-repo";
import {
  useTryOnPhoto,
  PICK_SETTLE_MS,
  type PhotoChoice,
} from "./use-try-on-photo";

const READY: RenderAnswer = {
  status: "ready",
  image_url: "https://signed.example/a.jpg",
  person_kind: "photo",
};
const FAST = { intervalMs: 1, timeoutMs: 1_000 };
const none: PhotoChoice = { fabric_id: null, colour_id: null };
const look = (render: unknown = null): TryOnLook =>
  parseLook({
    post_id: "p1",
    render,
    garment_3d: { status: "ready", glb_url: "/g.glb" },
  } as never);

beforeEach(() => {
  vi.clearAllMocks();
  repo.render.mockResolvedValue(READY);
  repo.deleteRender.mockResolvedValue(undefined);
  repo.setConsent.mockResolvedValue({ try_on_photo_consent: true });
});

describe("useTryOnPhoto", () => {
  it("asks nothing before the look is read", () => {
    const { result } = renderHook(() =>
      useTryOnPhoto("p1", null, none, true, FAST),
    );
    expect(result.current.state).toEqual({ kind: "idle" });
    expect(repo.render).not.toHaveBeenCalled();
  });

  it("asks nothing while the 3D garment is still queued", () => {
    const queued = parseLook({
      post_id: "p1",
      garment_3d: { status: "queued" },
    } as never);
    const { result } = renderHook(() =>
      useTryOnPhoto("p1", queued, none, true, FAST),
    );
    expect(result.current.state).toEqual({ kind: "idle" });
    expect(repo.render).not.toHaveBeenCalled();
  });

  it("renders, polls through 202 and lands on the picture", async () => {
    repo.render
      .mockResolvedValueOnce({ status: "rendering" })
      .mockResolvedValue(READY);
    const { result } = renderHook(() =>
      useTryOnPhoto("p1", look(), none, true, FAST),
    );
    await waitFor(() => expect(result.current.state.kind).toBe("ready"));
    expect(result.current.state).toMatchObject({
      picture: { imageUrl: READY.status === "ready" ? READY.image_url : "" },
    });
    expect(repo.render).toHaveBeenCalledTimes(2);
  });

  it("shows the previous picture at once and does not ask again", async () => {
    const { result } = renderHook(() =>
      useTryOnPhoto(
        "p1",
        look({ status: "ready", image_url: "/old.jpg", person_kind: "body" }),
        none,
        true,
        FAST,
      ),
    );
    await waitFor(() => expect(result.current.state.kind).toBe("ready"));
    expect(result.current.state).toMatchObject({
      picture: { imageUrl: "/old.jpg", personKind: "body" },
    });
    expect(repo.render).not.toHaveBeenCalled();
  });

  it("asks nothing while the 3D tab shows, and once on return", async () => {
    const l = look();
    const { result, rerender } = renderHook(
      ({ active }) => useTryOnPhoto("p1", l, none, active, FAST),
      { initialProps: { active: false } },
    );
    await new Promise((r) => setTimeout(r, 30));
    expect(repo.render).not.toHaveBeenCalled();
    rerender({ active: true });
    await waitFor(() => expect(result.current.state.kind).toBe("ready"));
    expect(repo.render).toHaveBeenCalledTimes(1);
  });

  it("settles a pick for 600 ms, asks with the chosen ids and keeps the old picture under the skeleton", async () => {
    const l = look();
    const { result, rerender } = renderHook(
      ({ choice }) => useTryOnPhoto("p1", l, choice, true, FAST),
      { initialProps: { choice: none } },
    );
    await waitFor(() => expect(result.current.state.kind).toBe("ready"));
    repo.render.mockImplementation(
      () => new Promise<RenderAnswer>(() => undefined),
    );
    rerender({ choice: { fabric_id: "satin", colour_id: "rose" } });
    rerender({ choice: { fabric_id: "satin", colour_id: "sage" } });
    expect(PICK_SETTLE_MS).toBe(600);
    expect(repo.render).toHaveBeenCalledTimes(1);
    await new Promise((r) => setTimeout(r, 300));
    expect(repo.render).toHaveBeenCalledTimes(1);
    await waitFor(() => expect(repo.render).toHaveBeenCalledTimes(2), {
      timeout: 1_500,
    });
    expect(repo.render.mock.calls[1]![1]).toEqual({
      fabric_id: "satin",
      colour_id: "sage",
    });
    await waitFor(() =>
      expect(result.current.state).toMatchObject({
        kind: "rendering",
        previous: { imageUrl: "https://signed.example/a.jpg" },
      }),
    );
  });

  it("asks consent on 409, then Allow saves it and renders again", async () => {
    repo.render
      .mockRejectedValueOnce(new ApiError("consent_required", "x", 409))
      .mockResolvedValue(READY);
    const { result } = renderHook(() =>
      useTryOnPhoto("p1", look(), none, true, FAST),
    );
    await waitFor(() => expect(result.current.state.kind).toBe("consent"));
    await act(() => result.current.allow());
    expect(repo.setConsent).toHaveBeenCalledWith(true);
    await waitFor(() => expect(result.current.state.kind).toBe("ready"));
  });

  it("Not Now saves a no, asks again, and a second consent ask falls to 3D only", async () => {
    repo.render.mockRejectedValue(new ApiError("consent_required", "x", 409));
    const { result } = renderHook(() =>
      useTryOnPhoto("p1", look(), none, true, FAST),
    );
    await waitFor(() => expect(result.current.state.kind).toBe("consent"));
    await act(() => result.current.decline());
    expect(repo.setConsent).toHaveBeenCalledWith(false);
    await waitFor(() => expect(result.current.state.kind).toBe("off"));
  });

  it("Not Now lands on the body picture when the server renders one", async () => {
    repo.render
      .mockRejectedValueOnce(new ApiError("consent_required", "x", 409))
      .mockResolvedValue({ ...READY, person_kind: "body" });
    const { result } = renderHook(() =>
      useTryOnPhoto("p1", look(), none, true, FAST),
    );
    await waitFor(() => expect(result.current.state.kind).toBe("consent"));
    await act(() => result.current.decline());
    await waitFor(() => expect(result.current.state.kind).toBe("ready"));
    expect(result.current.state).toMatchObject({
      picture: { personKind: "body" },
    });
  });

  it("hands off on no_person, reads 503 as off, and 429 as rate limited with Try Again", async () => {
    repo.render.mockRejectedValue(new ApiError("no_person", "x", 409));
    const { result: ra } = renderHook(() =>
      useTryOnPhoto("p1", look(), none, true, FAST),
    );
    await waitFor(() => expect(ra.current.state.kind).toBe("no_person"));
    repo.render.mockRejectedValue(
      new ApiError("capability_unavailable", "x", 503),
    );
    const { result: rb } = renderHook(() =>
      useTryOnPhoto("p1", look(), none, true, FAST),
    );
    await waitFor(() => expect(rb.current.state.kind).toBe("off"));
    repo.render.mockRejectedValueOnce(new ApiError("rate_limited", "x", 429));
    const { result: rc } = renderHook(() =>
      useTryOnPhoto("p1", look(), none, true, FAST),
    );
    await waitFor(() => expect(rc.current.state.kind).toBe("rate_limited"));
    repo.render.mockResolvedValue(READY);
    act(() => rc.current.retry());
    await waitFor(() => expect(rc.current.state.kind).toBe("ready"));
  });

  it("fails with Try Again after an error and renders on retry", async () => {
    repo.render
      .mockRejectedValueOnce(new ApiError("internal", "x", 500))
      .mockResolvedValue(READY);
    const { result } = renderHook(() =>
      useTryOnPhoto("p1", look(), none, true, FAST),
    );
    await waitFor(() => expect(result.current.state.kind).toBe("failed"));
    act(() => result.current.retry());
    await waitFor(() => expect(result.current.state.kind).toBe("ready"));
  });

  it("a picture the server holds as failed is not asked for again by itself", async () => {
    const { result } = renderHook(() =>
      useTryOnPhoto("p1", look({ status: "failed" }), none, true, FAST),
    );
    await waitFor(() => expect(result.current.state.kind).toBe("failed"));
    expect(repo.render).not.toHaveBeenCalled();
    act(() => result.current.retry());
    await waitFor(() => expect(result.current.state.kind).toBe("ready"));
  });

  it("a picture the provider could not make for want of credits reads as unavailable, held or just now", async () => {
    const view = renderHook(() =>
      useTryOnPhoto(
        "p1",
        look({ status: "failed", reason: "render_provider_out_of_credits" }),
        none,
        true,
        FAST,
      ),
    );
    await waitFor(() =>
      expect(view.result.current.state.kind).toBe("unavailable"),
    );
    expect(repo.render).not.toHaveBeenCalled();
    view.unmount();

    repo.render.mockResolvedValue({ status: "rendering" });
    repo.look.mockResolvedValue(
      look({ status: "failed", reason: "render_provider_out_of_credits" }),
    );
    const { result } = renderHook(() =>
      useTryOnPhoto("p1", look(), none, true, FAST),
    );
    await waitFor(() => expect(result.current.state.kind).toBe("unavailable"));
    expect(repo.render).toHaveBeenCalledTimes(1);
  });

  it("stops asking when the worker's render fails, so no hourly limit is spent", async () => {
    repo.render.mockResolvedValue({ status: "rendering" });
    repo.look.mockResolvedValue(look({ status: "failed" }));
    const { result } = renderHook(() =>
      useTryOnPhoto("p1", look(), none, true, FAST),
    );
    await waitFor(() => expect(result.current.state.kind).toBe("failed"));
    expect(repo.render).toHaveBeenCalledTimes(1);
  });

  it("deletes the pictures and says so; a failed delete is a failure", async () => {
    const { result } = renderHook(() =>
      useTryOnPhoto("p1", look(), none, true, FAST),
    );
    await waitFor(() => expect(result.current.state.kind).toBe("ready"));
    await act(() => result.current.remove());
    expect(repo.deleteRender).toHaveBeenCalledWith("p1");
    expect(result.current.state.kind).toBe("deleted");
    repo.deleteRender.mockRejectedValue(new ApiError("internal", "x", 500));
    await act(() => result.current.remove());
    expect(result.current.state.kind).toBe("failed");
  });
});

describe("useTryOnPhoto, a held picture and a changed pick", () => {
  it("a pick made in the 3D tab asks for a new picture on return, dimming the held one", async () => {
    repo.render.mockImplementation(
      () => new Promise<RenderAnswer>(() => undefined),
    );
    const l = look({
      status: "ready",
      image_url: "/old.jpg",
      person_kind: "photo",
    });
    const { result, rerender } = renderHook(
      ({ active, choice }: { active: boolean; choice: PhotoChoice }) =>
        useTryOnPhoto("p1", l, choice, active, FAST),
      { initialProps: { active: false, choice: none } },
    );
    expect(result.current.state).toMatchObject({ kind: "ready" });
    rerender({
      active: false,
      choice: { fabric_id: "satin", colour_id: null },
    });
    rerender({ active: true, choice: { fabric_id: "satin", colour_id: null } });
    await waitFor(() => expect(repo.render).toHaveBeenCalledTimes(1));
    expect(result.current.state).toMatchObject({
      kind: "rendering",
      previous: { imageUrl: "/old.jpg" },
    });
  });
});
