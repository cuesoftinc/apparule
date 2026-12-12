import { afterEach, describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";
import {
  SAFETY_RETRY_MS,
  SAFETY_WAIT_MS,
  isSafetyCheckUnavailable,
  throughColdStart,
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
});
