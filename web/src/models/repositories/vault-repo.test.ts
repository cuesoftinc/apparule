// The real-backend capture: a retried create with no ticket is only read, and
// the photos are sent again while the safety check starts, for a bounded time.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";

const apiFetch = vi.fn();
vi.mock("@/lib/api", async (actual) => ({
  ...(await actual<typeof import("@/lib/api")>()),
  apiFetch: (...a: unknown[]) => apiFetch(...a),
}));
vi.mock("@/config/env", () => ({ env: { testMode: false } }));

import { SAFETY_RETRY_MS, SAFETY_WAIT_MS } from "./upload";
import {
  MEASURING_WAIT_MS,
  RESULT_READ_FAILURES,
  vaultRepo,
} from "./vault-repo";

const ticket = {
  ticket: "t",
  url: "/api/v1/uploads",
  fields: ["image_front", "image_side"],
  max_files: 2,
  max_bytes: 1,
  expires_at: "",
};
const session = (status: string, extra: object = {}) => ({
  id: "sess-1",
  status,
  measurements: [],
  created_at: "2026-12-07T00:00:00Z",
  ...extra,
});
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
const file = (name: string) => new File(["x"], name, { type: "image/jpeg" });

let uploads: number;
function backend(uploadAnswers: Array<() => unknown>, created: object) {
  uploads = 0;
  apiFetch.mockImplementation(async (url: string) => {
    if (url === "/v1/me/sessions") return created;
    if (url === ticket.url) {
      const answer =
        uploadAnswers[Math.min(uploads, uploadAnswers.length - 1)]!;
      uploads++;
      return answer();
    }
    if (url === "/v1/sessions/sess-1") return session("pending_save");
    throw new Error("unexpected " + url);
  });
}

const capture = (onStarting = vi.fn()) =>
  vaultRepo.createCaptureSession(
    file("f.jpg"),
    file("s.jpg"),
    168,
    "key-1",
    onStarting,
  );

beforeEach(() => {
  vi.useFakeTimers();
  apiFetch.mockReset();
});
afterEach(() => vi.useRealTimers());

describe("captureOnBackend", () => {
  it("sends the photos again while the safety check starts, then measures", async () => {
    const onStarting = vi.fn();
    backend(
      [
        () => Promise.reject(coldGate()),
        () => Promise.reject(coldGate()),
        () => Promise.resolve({}),
      ],
      session("awaiting_upload", { upload: ticket }),
    );
    const done = capture(onStarting);
    await vi.advanceTimersByTimeAsync(2 * SAFETY_RETRY_MS + 2000);
    await expect(done).resolves.toMatchObject({ status: "pending_save" });
    expect(uploads).toBe(3);
    expect(onStarting).toHaveBeenCalledTimes(2);
  });

  it("stops waiting after SAFETY_WAIT_MS and lets the 503 stand", async () => {
    backend(
      [() => Promise.reject(coldGate())],
      session("awaiting_upload", { upload: ticket }),
    );
    const done = capture();
    const settled = expect(done).rejects.toMatchObject({
      status: 503,
      details: { reason: "moderation_unavailable" },
    });
    await vi.advanceTimersByTimeAsync(SAFETY_WAIT_MS + 5000);
    await settled;
    // The first send, then one every SAFETY_RETRY_MS until the bound.
    expect(uploads).toBe(1 + Math.floor(SAFETY_WAIT_MS / SAFETY_RETRY_MS));
  });

  it("any other refusal is not retried", async () => {
    backend(
      [
        () =>
          Promise.reject(
            new ApiError("refused_unsafe", "No", 422, { pose: "side" }),
          ),
      ],
      session("awaiting_upload", { upload: ticket }),
    );
    await expect(capture()).rejects.toMatchObject({ code: "refused_unsafe" });
    expect(uploads).toBe(1);
  });

  it("a session that failed its measuring is deleted and says so, not as a lost upload", async () => {
    apiFetch.mockImplementation(
      async (url: string, init?: { method?: string }) => {
        if (url === "/v1/me/sessions")
          return session("awaiting_upload", { upload: ticket });
        if (url === ticket.url) return {};
        if (url === "/v1/sessions/sess-1" && init?.method === "DELETE")
          return undefined;
        if (url === "/v1/sessions/sess-1")
          return session("failed", { error_code: "pipeline_busy" });
        throw new Error("unexpected " + url);
      },
    );
    await expect(capture()).rejects.toMatchObject({ code: "pipeline_busy" });
    expect(apiFetch).toHaveBeenCalledWith("/v1/sessions/sess-1", {
      method: "DELETE",
    });
  });

  it("waits past common's 180 s fail before calling a capture too slow", async () => {
    let reads = 0;
    apiFetch.mockImplementation(
      async (url: string, init?: { method?: string }) => {
        if (url === "/v1/me/sessions")
          return session("awaiting_upload", { upload: ticket });
        if (url === ticket.url) return {};
        if (init?.method === "DELETE") return undefined;
        reads++;
        return session("processing");
      },
    );
    const done = capture();
    const settled = expect(done).rejects.toMatchObject({
      code: "pipeline_busy",
    });
    await vi.advanceTimersByTimeAsync(185_000);
    // Still waiting: common fails a stuck capture at 180 s, not the client.
    expect(reads).toBeGreaterThan(100);
    await vi.advanceTimersByTimeAsync(MEASURING_WAIT_MS);
    await settled;
  });

  it("a result that can't be read after the photos are in is not a lost upload", async () => {
    let reads = 0;
    apiFetch.mockImplementation(async (url: string) => {
      if (url === "/v1/me/sessions")
        return session("awaiting_upload", { upload: ticket });
      if (url === ticket.url) return {};
      reads++;
      throw new TypeError("Network request failed");
    });
    const done = capture();
    const settled = expect(done).rejects.toMatchObject({
      code: "results_unreachable",
    });
    await vi.advanceTimersByTimeAsync(20_000);
    await settled;
    expect(reads).toBe(RESULT_READ_FAILURES);
  });

  it("one failed read is read again", async () => {
    let reads = 0;
    apiFetch.mockImplementation(async (url: string) => {
      if (url === "/v1/me/sessions")
        return session("awaiting_upload", { upload: ticket });
      if (url === ticket.url) return {};
      if (reads++ === 0) throw new TypeError("Network request failed");
      return session("pending_save");
    });
    const done = capture();
    await vi.advanceTimersByTimeAsync(5000);
    await expect(done).resolves.toMatchObject({ status: "pending_save" });
  });

  it("a retried create of a session past its upload sends nothing and reads the result", async () => {
    backend([() => Promise.resolve({})], session("processing"));
    const done = capture();
    await vi.advanceTimersByTimeAsync(2000);
    await expect(done).resolves.toMatchObject({ status: "pending_save" });
    expect(uploads).toBe(0);
  });
});
