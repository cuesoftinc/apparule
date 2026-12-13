// The host's calls on a live: the running order and the two moderation actions.
import { beforeEach, describe, expect, it, vi } from "vitest";

const apiFetch = vi.fn();
vi.mock("@/lib/api", async (actual) => ({
  ...(await actual<typeof import("@/lib/api")>()),
  apiFetch: (...a: unknown[]) => apiFetch(...a),
}));

import { liveScaleRepo } from "./live-scale-repo";

beforeEach(() => apiFetch.mockReset().mockResolvedValue(undefined));

describe("liveScaleRepo host calls", () => {
  it("hides a comment", async () => {
    await liveScaleRepo.hideComment("live-1", "c9");
    expect(apiFetch).toHaveBeenCalledWith("/v1/live/live-1/comments/c9/hide", {
      method: "POST",
    });
  });

  it("mutes a viewer by account id", async () => {
    await liveScaleRepo.mute("live-1", "acc-3");
    expect(apiFetch).toHaveBeenCalledWith("/v1/live/live-1/mutes", {
      method: "POST",
      json: { account_id: "acc-3" },
    });
  });

  it("sets the running order as post ids", async () => {
    apiFetch.mockResolvedValue({ items: [{ id: "l1" }] });
    expect(await liveScaleRepo.setLooks("live-1", ["p2", "p1"])).toEqual([
      { id: "l1" },
    ]);
    expect(apiFetch).toHaveBeenCalledWith("/v1/live/live-1/looks", {
      method: "PUT",
      json: { post_ids: ["p2", "p1"] },
    });
  });
});
