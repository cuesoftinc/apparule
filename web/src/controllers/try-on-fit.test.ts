import { describe, expect, it, vi } from "vitest";
import { ApiError } from "@/lib/api";
import type { FitAnswer } from "@/models";
import { FIT_POLL_MS, FIT_TIMEOUT_MS, fitPauseMs, runFit } from "./try-on-fit";

const ready: FitAnswer = {
  status: "ready",
  glb_url: "/fit.glb",
  body_included: true,
};
const processing: FitAnswer = { status: "processing" };

/** A clock the fake wait moves. */
function clock() {
  let t = 0;
  return {
    now: () => t,
    wait: async (ms: number) => {
      t += ms;
    },
  };
}

describe("runFit", () => {
  it("returns the glb of a 200 at once", async () => {
    const fit = vi.fn().mockResolvedValue(ready);
    expect(await runFit(fit, clock())).toEqual({
      kind: "ready",
      glbUrl: "/fit.glb",
    });
    expect(fit).toHaveBeenCalledTimes(1);
  });

  it("asks again every 3 s while the answer is 202", async () => {
    const c = clock();
    const waits: number[] = [];
    const fit = vi
      .fn()
      .mockResolvedValueOnce(processing)
      .mockResolvedValueOnce(processing)
      .mockResolvedValueOnce(ready);
    const outcome = await runFit(fit, {
      now: c.now,
      wait: async (ms) => {
        waits.push(ms);
        await c.wait(ms);
      },
    });
    expect(outcome.kind).toBe("ready");
    expect(waits).toEqual([FIT_POLL_MS, FIT_POLL_MS]);
  });

  it("backs off from 3 s to 12 s", () => {
    expect([1, 9, 10, 20, 30, 99].map((n) => fitPauseMs(n))).toEqual([
      3_000, 3_000, 6_000, 9_000, 12_000, 12_000,
    ]);
  });

  it("gives up with a timeout after four minutes, never leaving Fitting on screen", async () => {
    const c = clock();
    const fit = vi.fn().mockResolvedValue(processing);
    expect(await runFit(fit, c)).toEqual({ kind: "timeout" });
    expect(FIT_TIMEOUT_MS).toBe(240_000);
    expect(c.now()).toBeGreaterThan(200_000);
    expect(c.now()).toBeLessThanOrEqual(FIT_TIMEOUT_MS);
  });

  it("asks again through a 503 from a restarting fitter, and times out if it stays down", async () => {
    const c = clock();
    const down = new ApiError("unavailable", "Fitter busy", 503);
    const fit = vi
      .fn()
      .mockRejectedValueOnce(down)
      .mockRejectedValueOnce(down)
      .mockResolvedValueOnce(ready);
    expect((await runFit(fit, c)).kind).toBe("ready");
    expect(fit).toHaveBeenCalledTimes(3);
    const always = vi.fn().mockRejectedValue(down);
    expect(await runFit(always, clock())).toEqual({ kind: "timeout" });
  });

  it("still answers a fit that lands after two minutes", async () => {
    const c = clock();
    const fit = vi.fn(async () => (c.now() < 130_000 ? processing : ready));
    expect((await runFit(fit, c)).kind).toBe("ready");
  });

  it("sorts a 409 no_measurements, a 404 and a failure", async () => {
    const refuse = (status: number, code: string) =>
      runFit(() => Promise.reject(new ApiError(code, "x", status)), clock());
    expect(await refuse(409, "no_measurements")).toEqual({
      kind: "no_measurements",
    });
    expect(await refuse(404, "not_found")).toEqual({ kind: "unavailable" });
    expect(await refuse(500, "internal")).toEqual({
      kind: "error",
      offline: false,
    });
    expect(
      await runFit(() => Promise.reject(new TypeError("net")), clock()),
    ).toEqual({ kind: "error", offline: true });
  });

  it("stops asking once cancelled", async () => {
    const abort = new AbortController();
    const fit = vi.fn(async () => {
      abort.abort();
      return processing;
    });
    expect(await runFit(fit, { ...clock(), signal: abort.signal })).toEqual({
      kind: "cancelled",
    });
    expect(fit).toHaveBeenCalledTimes(1);
  });
});
