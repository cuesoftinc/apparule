import { describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";
import type { RenderAnswer } from "@/models";
import {
  PROVIDER_UNAVAILABLE,
  RENDER_POLL_MS,
  RENDER_TIMEOUT_MS,
  failureOf,
  runRender,
} from "./try-on-render";

const ready: RenderAnswer = {
  status: "ready",
  image_url: "https://signed.example/pic.jpg",
  person_kind: "photo",
};
const rendering: RenderAnswer = { status: "rendering" };

function clock() {
  let t = 0;
  return {
    now: () => t,
    wait: async (ms: number) => {
      t += ms;
    },
  };
}

describe("runRender", () => {
  it("polls every 3 s for up to 6 minutes, past the worker's 300 s", () => {
    expect(RENDER_POLL_MS).toBe(3_000);
    expect(RENDER_TIMEOUT_MS).toBe(360_000);
  });

  it("returns a 200 picture at once", async () => {
    const render = vi.fn().mockResolvedValue(ready);
    expect(await runRender(render, undefined, clock())).toEqual({
      kind: "ready",
      imageUrl: "https://signed.example/pic.jpg",
      personKind: "photo",
    });
    expect(render).toHaveBeenCalledTimes(1);
  });

  it("asks again every 3 s while the answer is 202", async () => {
    const c = clock();
    const waits: number[] = [];
    const render = vi
      .fn()
      .mockResolvedValueOnce(rendering)
      .mockResolvedValueOnce(rendering)
      .mockResolvedValue(ready);
    expect(
      await runRender(render, undefined, {
        ...c,
        wait: async (ms) => {
          waits.push(ms);
          await c.wait(ms);
        },
      }),
    ).toMatchObject({ kind: "ready" });
    expect(waits).toEqual([3_000, 3_000]);
  });

  it("times out after 6 minutes of 202", async () => {
    const render = vi.fn().mockResolvedValue(rendering);
    expect(await runRender(render, undefined, clock())).toEqual({
      kind: "timeout",
    });
    expect(render).toHaveBeenCalledTimes(121);
  });

  it("reads details.next of a no_person refusal", async () => {
    const render = vi
      .fn()
      .mockRejectedValue(
        new ApiError("no_person", "x", 409, { next: "choose_look" }),
      );
    expect(await runRender(render, undefined, clock())).toEqual({
      kind: "no_person",
      next: "choose_look",
    });
  });

  it.each([
    [409, "no_person", { kind: "no_person", next: "capture_photo" }],
    [409, "consent_required", { kind: "consent_required" }],
    [409, "body_choice_required", { kind: "body_choice_required" }],
    [
      429,
      "rate_limited",
      {
        kind: "rate_limited",
        limit: { reason: null, max: null, resetAt: null },
      },
    ],
    [503, "capability_unavailable", { kind: "capability_off" }],
    [404, "not_found", { kind: "not_found" }],
    [500, "internal", { kind: "error", offline: false }],
  ])("maps %i %s", async (status, code, expected) => {
    const render = vi.fn().mockRejectedValue(new ApiError(code, "x", status));
    expect(await runRender(render, undefined, clock())).toEqual(expected);
  });

  it("reads a network failure as offline", async () => {
    const render = vi.fn().mockRejectedValue(new TypeError("fetch failed"));
    expect(await runRender(render, undefined, clock())).toEqual({
      kind: "error",
      offline: true,
    });
  });

  it("is cancelled when its signal aborts", async () => {
    const controller = new AbortController();
    const render = vi.fn(async () => {
      controller.abort();
      return rendering;
    });
    expect(
      await runRender(render, undefined, {
        ...clock(),
        signal: controller.signal,
      }),
    ).toEqual({ kind: "cancelled" });
  });

  it("stops asking once the server reads the render as failed", async () => {
    const render = vi.fn().mockResolvedValue(rendering);
    const failed = vi.fn().mockResolvedValue("error");
    expect(await runRender(render, failed, clock())).toEqual({
      kind: "error",
      offline: false,
    });
    expect(render).toHaveBeenCalledTimes(1);
  });

  it("says Photo Try On is unavailable when the provider is out of credits", async () => {
    const render = vi.fn().mockResolvedValue(rendering);
    const failed = vi.fn().mockResolvedValue("unavailable");
    expect(await runRender(render, failed, clock())).toEqual({
      kind: "unavailable",
    });
    expect(render).toHaveBeenCalledTimes(1);
  });

  it("reads a stored picture's failure from its reason", () => {
    expect(failureOf(null)).toBeNull();
    expect(failureOf({ status: "rendering" })).toBeNull();
    expect(failureOf({ status: "failed", reason: "render_failed" })).toBe(
      "error",
    );
    expect(failureOf({ status: "failed" })).toBe("error");
    expect(failureOf({ status: "failed", reason: PROVIDER_UNAVAILABLE })).toBe(
      "unavailable",
    );
  });
});
