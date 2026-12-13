// The host's running order and chat moderation.
import { act, renderHook, waitFor } from "@testing-library/react";
import { beforeEach, describe, expect, it, vi } from "vitest";

const repo = vi.hoisted(() => ({
  looks: vi.fn(),
  setLooks: vi.fn(),
  hideComment: vi.fn(),
  mute: vi.fn(),
}));
vi.mock("@/models/repositories/live-scale-repo", () => ({
  liveScaleRepo: repo,
}));

import { useHostModeration, useHostRunway } from "./use-live-scale";

beforeEach(() => {
  Object.values(repo).forEach((fn) => fn.mockReset());
  repo.looks.mockResolvedValue([]);
});

describe("useHostRunway.setOrder", () => {
  it("sends the post ids and shows the order the API returns", async () => {
    repo.setLooks.mockResolvedValue([{ id: "l2", post_id: "p2" }]);
    const { result } = renderHook(() => useHostRunway("live-1", null));
    await act(async () => {
      expect(await result.current.setOrder(["p2"])).toBe(true);
    });
    expect(repo.setLooks).toHaveBeenCalledWith("live-1", ["p2"]);
    expect(result.current.looks).toEqual([{ id: "l2", post_id: "p2" }]);
    expect(result.current.note).toBe("order");
  });

  it("reports false and a failed note when the order is refused", async () => {
    repo.setLooks.mockRejectedValue(new Error("no"));
    const { result } = renderHook(() => useHostRunway("live-1", null));
    await act(async () => {
      expect(await result.current.setOrder(["p2"])).toBe(false);
    });
    expect(result.current.note).toBe("failed");
  });
});

describe("useHostModeration", () => {
  it("hides a comment and mutes a viewer through the API", async () => {
    const notify = vi.fn();
    repo.hideComment.mockResolvedValue(undefined);
    repo.mute.mockResolvedValue(undefined);
    const { result } = renderHook(() => useHostModeration("live-1", notify));
    await act(() => result.current.hide("c1"));
    await act(() => result.current.mute("acc-1"));
    expect(repo.hideComment).toHaveBeenCalledWith("live-1", "c1");
    expect(repo.mute).toHaveBeenCalledWith("live-1", "acc-1");
    await waitFor(() => expect(result.current.hidden.has("c1")).toBe(true));
    expect(result.current.muted.has("acc-1")).toBe(true);
    expect(notify.mock.calls).toEqual([["hidden"], ["muted"]]);
  });

  it("keeps the comment and says it failed when the call fails", async () => {
    const notify = vi.fn();
    repo.hideComment.mockRejectedValue(new Error("no"));
    const { result } = renderHook(() => useHostModeration("live-1", notify));
    await act(() => result.current.hide("c1"));
    expect(result.current.hidden.has("c1")).toBe(false);
    expect(notify).toHaveBeenCalledWith("failed");
  });
});
