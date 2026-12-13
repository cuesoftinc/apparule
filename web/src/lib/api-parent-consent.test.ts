// A refusal for an account that waits for its parent's approval is also
// announced on window, so the shell can say why wherever it happened.
import { afterEach, describe, expect, it, vi } from "vitest";
import { ApiError, apiFetch, PARENT_CONSENT_PENDING } from "./api";

function reply(status: number, reason: string) {
  return new Response(
    JSON.stringify({
      error: { code: "forbidden", message: "no", details: { reason } },
    }),
    { status, headers: { "Content-Type": "application/json" } },
  );
}

afterEach(() => vi.unstubAllGlobals());

describe("apiFetch and the parent wait", () => {
  it("announces parent_consent_pending and still throws", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn().mockResolvedValue(reply(403, "parent_consent_pending")),
    );
    const heard = vi.fn();
    window.addEventListener(PARENT_CONSENT_PENDING, heard);
    await expect(
      apiFetch("/v1/posts", { method: "POST" }),
    ).rejects.toBeInstanceOf(ApiError);
    window.removeEventListener(PARENT_CONSENT_PENDING, heard);
    expect(heard).toHaveBeenCalledTimes(1);
  });

  it("other refusals are not the parent wait", async () => {
    const heard = vi.fn();
    window.addEventListener(PARENT_CONSENT_PENDING, heard);
    for (const [status, reason] of [
      [403, "age_band"],
      [422, "parent_consent_pending"],
    ] as const) {
      vi.stubGlobal("fetch", vi.fn().mockResolvedValue(reply(status, reason)));
      await expect(
        apiFetch("/v1/posts", { method: "POST" }),
      ).rejects.toBeInstanceOf(ApiError);
    }
    window.removeEventListener(PARENT_CONSENT_PENDING, heard);
    expect(heard).not.toHaveBeenCalled();
  });
});
