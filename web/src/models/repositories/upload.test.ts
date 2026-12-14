import { afterEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";
import {
  SAFETY_HOLD_LINE_MS,
  SAFETY_RETRY_MS,
  SAFETY_WAIT_MS,
  isSafetyCheckUnavailable,
  throughColdStart,
  uploadFailure,
} from "./upload";

afterEach(() => vi.useRealTimers());

describe("cold start", () => {
  it("reads the gateway's own 503 and a proxy's bare 503 as the safety check starting", () => {
    expect(
      isSafetyCheckUnavailable(
        new ApiError("service_unavailable", "x", 503, {
          reason: "moderation_unavailable",
        }),
      ),
    ).toBe(true);
    expect(
      isSafetyCheckUnavailable(new ApiError("unknown_error", "x", 503)),
    ).toBe(true);
    expect(
      isSafetyCheckUnavailable(
        new ApiError("capability_unavailable", "x", 503),
      ),
    ).toBe(false);
  });

  it("sends again while it starts, says so, then fails with a 503 that names the safety check", async () => {
    vi.useFakeTimers();
    const send = vi
      .fn()
      .mockRejectedValue(new ApiError("unknown_error", "x", 503));
    const starting = vi.fn();
    const done = throughColdStart(send, starting).catch((e: unknown) => e);
    await vi.advanceTimersByTimeAsync(SAFETY_WAIT_MS + SAFETY_RETRY_MS);
    const error = await done;
    expect(starting).toHaveBeenCalled();
    expect(send.mock.calls.length).toBeGreaterThan(2);
    expect(error).toBeInstanceOf(ApiError);
    expect((error as ApiError).status).toBe(503);
  });

  it("gives up on a try that never answers and tries again", async () => {
    vi.useFakeTimers();
    const send = vi
      .fn()
      .mockRejectedValueOnce(new DOMException("timed out", "TimeoutError"))
      .mockResolvedValue("stored");
    const done = throughColdStart(send);
    await vi.advanceTimersByTimeAsync(SAFETY_RETRY_MS);
    await expect(done).resolves.toBe("stored");
  });

  it("says the check is starting while the gateway holds a sent try", async () => {
    vi.useFakeTimers();
    const starting = vi.fn();
    const done = throughColdStart(
      (sent) =>
        new Promise<string>((resolve) => {
          // Bytes flow for 20 s, then the gateway holds the answer.
          for (let s = 1; s <= 20; s++) setTimeout(sent, s * 1_000);
          setTimeout(() => resolve("stored"), 90_000);
        }),
      starting,
    );
    await vi.advanceTimersByTimeAsync(20_000 + SAFETY_HOLD_LINE_MS - 1);
    expect(starting).not.toHaveBeenCalled();
    await vi.advanceTimersByTimeAsync(1);
    expect(starting).toHaveBeenCalledTimes(1);
    await vi.advanceTimersByTimeAsync(90_000);
    await expect(done).resolves.toBe("stored");
    expect(starting).toHaveBeenCalledTimes(1);
  });
});

describe("platform refusals and failure kinds", () => {
  it("treats an envelope-less 429 or 500 as the safety check starting and sends again", async () => {
    vi.useFakeTimers();
    expect(
      isSafetyCheckUnavailable(new ApiError("unknown_error", "x", 429)),
    ).toBe(true);
    expect(
      isSafetyCheckUnavailable(new ApiError("unknown_error", "x", 500)),
    ).toBe(true);
    expect(isSafetyCheckUnavailable(new ApiError("internal", "x", 500))).toBe(
      false,
    );
    const send = vi
      .fn()
      .mockRejectedValueOnce(new ApiError("unknown_error", "x", 429))
      .mockResolvedValue("stored");
    const done = throughColdStart(send);
    await vi.advanceTimersByTimeAsync(SAFETY_RETRY_MS);
    await expect(done).resolves.toBe("stored");
    expect(send).toHaveBeenCalledTimes(2);
  });

  it("measures the wait from the first send", async () => {
    vi.useFakeTimers();
    const send = vi
      .fn()
      .mockRejectedValue(new ApiError("unknown_error", "x", 429));
    const done = throughColdStart(send).catch((e: unknown) => e);
    await vi.advanceTimersByTimeAsync(SAFETY_WAIT_MS + SAFETY_RETRY_MS);
    await done;
    expect(send).toHaveBeenCalledTimes(1 + SAFETY_WAIT_MS / SAFETY_RETRY_MS);
  });

  it("gives each answer its own copy", () => {
    const starting = uploadFailure(new ApiError("unknown_error", "x", 429));
    expect(starting).toMatchObject({ kind: "starting", retry: true });
    expect(starting.message).toMatch(/still starting/);
    const busy = uploadFailure(
      new ApiError("rate_limited", "Wait until 3 PM.", 429),
    );
    expect(busy).toEqual({
      kind: "busy",
      message: "Wait until 3 PM.",
      retry: false,
    });
    const paused = uploadFailure(
      new ApiError("uploads_paused", "Paused until 5 PM.", 429),
    );
    expect(paused).toEqual({
      kind: "paused",
      message: "Paused until 5 PM.",
      retry: false,
    });
    expect(uploadFailure(new ApiError("internal", "x", 500)).kind).toBe(
      "unavailable",
    );
  });
});

describe("uploadWithTicket", () => {
  it("refuses a HEIC measurement photo before sending it", async () => {
    vi.resetModules();
    const apiFetch = vi.fn(async () => ({}));
    vi.doMock("@/lib/api", async (actual) => ({
      ...(await actual<typeof import("@/lib/api")>()),
      apiFetch,
    }));
    const { uploadWithTicket: upload } = await import("./upload");
    const heic = new File(["h"], "IMG_0001.HEIC", { type: "image/heic" });
    await expect(
      upload(
        {
          ticket: "t",
          url: "/api/v1/uploads",
          fields: [],
          max_files: 2,
          max_bytes: 1,
          expires_at: "",
        },
        [["image_front", heic]],
      ),
    ).rejects.toMatchObject({ status: 415, code: "unsupported_type" });
    expect(apiFetch).not.toHaveBeenCalled();
  });

  it("shrinks a post photo but sends the measurement photos exactly as taken", async () => {
    vi.resetModules();
    const shrinkOnce = vi.fn(
      async (f: File) => new File([f], `small-${f.name}`, { type: f.type }),
    );
    const apiFetch = vi.fn(async () => ({}));
    vi.doMock("@/lib/shrink-photo", async (actual) => ({
      ...(await actual<typeof import("@/lib/shrink-photo")>()),
      shrinkOnce,
    }));
    vi.doMock("@/lib/api", async (actual) => ({
      ...(await actual<typeof import("@/lib/api")>()),
      apiFetch,
    }));
    const { uploadWithTicket: upload } = await import("./upload");
    const front = new File(["f"], "front.jpg", { type: "image/jpeg" });
    const side = new File(["s"], "side.jpg", { type: "image/jpeg" });
    const look = new File(["l"], "look.jpg", { type: "image/jpeg" });
    const ticket = {
      ticket: "t",
      url: "/api/v1/uploads",
      fields: [],
      max_files: 3,
      max_bytes: 1,
      expires_at: "",
    };
    await upload(ticket, [
      ["image_front", front],
      ["image_side", side],
    ]);
    await upload(ticket, [["images", look]]);
    expect(shrinkOnce).toHaveBeenCalledTimes(1);
    expect(shrinkOnce).toHaveBeenCalledWith(look);
    const sent = (
      apiFetch.mock.calls as unknown as [string, { body: FormData }][]
    ).map(([, init]) => init.body);
    expect(sent[0]!.get("image_front")).toBe(front);
    expect(sent[0]!.get("image_side")).toBe(side);
    expect((sent[1]!.get("images") as File).name).toBe("small-look.jpg");
    vi.doUnmock("@/lib/shrink-photo");
    vi.doUnmock("@/lib/api");
  });
});
