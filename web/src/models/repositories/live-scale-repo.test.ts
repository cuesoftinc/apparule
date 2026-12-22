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
