// A failed call always reads as a failure: an error envelope with no message
// (`{"error":{"code":"internal"}}`) once made an ApiError whose message was
// empty, so a view that tests `error ? …` drew the vault's empty state, "No
// measurements yet", on a 500.
import { afterEach, describe, expect, it, vi } from "vitest";
import { ApiError, apiFetch } from "./api";

afterEach(() => vi.unstubAllGlobals());

const answer = (status: number, body: unknown) =>
  vi.stubGlobal(
    "fetch",
    vi.fn(async () => new Response(JSON.stringify(body), { status })),
  );

describe("apiFetch failures", () => {
  it("an envelope with no message still carries one", async () => {
    answer(500, { error: { code: "internal" } });
    const failure = await apiFetch("/v1/me/sessions").catch((e: unknown) => e);
    expect(failure).toBeInstanceOf(ApiError);
    expect((failure as ApiError).code).toBe("internal");
    expect((failure as ApiError).message).not.toBe("");
  });

  it("an envelope's own message is kept", async () => {
    answer(500, { error: { code: "internal", message: "boom" } });
    const failure = await apiFetch("/v1/me/sessions").catch((e: unknown) => e);
    expect((failure as ApiError).message).toBe("boom");
  });
});
