// Every image upload on the real backend goes through the same scale-to-zero
// safety check as the measurement photos: the first one after a quiet spell
// waits for it to start, for a bounded time, and says so.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";

const apiFetch = vi.fn();
vi.mock("@/lib/api", async (actual) => ({
  ...(await actual<typeof import("@/lib/api")>()),
  apiFetch: (...a: unknown[]) => apiFetch(...a),
}));
vi.mock("@/config/env", () => ({ env: { testMode: false } }));

import { postsRepo } from "./posts-repo";
import { SAFETY_RETRY_MS, SAFETY_WAIT_MS } from "./upload";

const upload = {
  ticket: "t",
  url: "/api/v1/uploads",
  fields: ["images"],
  max_files: 1,
  max_bytes: 1,
  expires_at: "",
};
const coldGate = () =>
  new ApiError(
    "service_unavailable",
    "Uploads are temporarily unavailable",
    503,
    {
      reason: "moderation_unavailable",
      retry_after: 30,
    },
  );
const image = () => new File(["x"], "look.jpg", { type: "image/jpeg" });

let sends: number;
function backend(answers: Array<() => unknown>) {
  sends = 0;
  apiFetch.mockImplementation(async (url: string) => {
    if (url === "/v1/media/tickets")
      return { id: "b1", status: "awaiting_upload", items: [], upload };
    if (url === upload.url) {
      const answer = answers[Math.min(sends, answers.length - 1)]!;
      sends++;
      return answer();
    }
    if (url === "/v1/media/batches/b1")
      return {
        id: "b1",
        status: "ready",
        items: [{ id: "m1", url: "/m1", width: 1, height: 1 }],
      };
    throw new Error("unexpected " + url);
  });
}

beforeEach(() => {
  vi.useFakeTimers();
  apiFetch.mockReset();
});
afterEach(() => vi.useRealTimers());

describe("postsRepo.uploadMedia", () => {
  it("sends the file again while the safety check starts, and says so", async () => {
    backend([
      () => Promise.reject(coldGate()),
      () => Promise.reject(coldGate()),
      () => Promise.resolve({}),
    ]);
    const onSafetyCheckStarting = vi.fn();
    const done = postsRepo.uploadMedia(image(), {
      kind: "story",
      onSafetyCheckStarting,
    });
    await vi.advanceTimersByTimeAsync(2 * SAFETY_RETRY_MS + 2000);
    await expect(done).resolves.toEqual({ id: "m1", url: "/m1" });
    expect(sends).toBe(3);
    expect(onSafetyCheckStarting).toHaveBeenCalledTimes(2);
  });

  it("stops after SAFETY_WAIT_MS and lets the 503 stand", async () => {
    backend([() => Promise.reject(coldGate())]);
    const done = postsRepo.uploadMedia(image());
    const settled = expect(done).rejects.toMatchObject({ status: 503 });
    await vi.advanceTimersByTimeAsync(SAFETY_WAIT_MS + 5000);
    await settled;
    expect(sends).toBe(1 + Math.floor(SAFETY_WAIT_MS / SAFETY_RETRY_MS));
  });

  it("a gate refusal is never sent again", async () => {
    backend([
      () =>
        Promise.reject(
          new ApiError("refused_unsafe", "This photo can't be posted", 422),
        ),
    ]);
    await expect(postsRepo.uploadMedia(image())).rejects.toMatchObject({
      code: "refused_unsafe",
    });
    expect(sends).toBe(1);
  });
});

describe("postsRepo.uploadMedia kinds", () => {
  it("reserves a ticket of the event_cover kind for a portfolio picture", async () => {
    backend([() => Promise.resolve({})]);
    await postsRepo.uploadMedia(image(), { kind: "event_cover" });
    expect(apiFetch.mock.calls[0]).toEqual([
      "/v1/media/tickets",
      expect.objectContaining({ json: { kind: "event_cover", count: 1 } }),
    ]);
  });

  it("reserves a ticket of the avatar kind for a profile photo", async () => {
    backend([() => Promise.resolve({})]);
    await postsRepo.uploadMedia(image(), { kind: "avatar" });
    expect(apiFetch.mock.calls[0]).toEqual([
      "/v1/media/tickets",
      expect.objectContaining({ json: { kind: "avatar", count: 1 } }),
    ]);
  });
});
