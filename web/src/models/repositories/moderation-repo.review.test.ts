// Under Review reads the caller's own held items: GET /me/under-review/{id}.
import { beforeEach, describe, expect, it, vi } from "vitest";

const apiFetch = vi.fn();
vi.mock("@/lib/api", () => ({ apiFetch: (...a: unknown[]) => apiFetch(...a) }));

import { moderationRepo } from "./moderation-repo";

beforeEach(() => {
  apiFetch.mockReset();
});

describe("moderationRepo under review", () => {
  it("reads one held item and shapes it as a review status", async () => {
    apiFetch.mockResolvedValue({
      id: "story-9",
      kind: "story",
      title: "Sale today",
      posted_at: "2026-12-09T10:00:00Z",
      thumb_url: "https://cdn.test/t.jpg",
      step: 2,
      steps: 4,
    });
    const review = await moderationRepo.reviewStatus("story-9");
    expect(apiFetch).toHaveBeenCalledWith("/v1/me/under-review/story-9");
    expect(review).toMatchObject({
      post_id: "story-9",
      kind: "story",
      caption: "Sale today",
      step: 2,
      steps: 4,
      reason: "",
    });
  });

  it("lists the caller's held items", async () => {
    apiFetch.mockResolvedValue({ items: [] });
    await moderationRepo.underReview();
    expect(apiFetch).toHaveBeenCalledWith("/v1/me/under-review");
  });
});
