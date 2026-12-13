// Concurrent identical reads share one call; a write ends the sharing; a refusal carries its Retry-After.
import { afterEach, describe, expect, it, vi } from "vitest";
import { ApiError, apiFetch } from "./api";

afterEach(() => vi.unstubAllGlobals());

const serve = () => {
  const fetchMock = vi.fn(
    async () =>
      new Response(JSON.stringify({ items: [] }), {
        status: 200,
      }),
  );
  vi.stubGlobal("fetch", fetchMock);
  return fetchMock;
};

describe("apiFetch shared reads", () => {
  it("answers two reads of one path made together with one call", async () => {
    const fetchMock = serve();
    const [a, b] = await Promise.all([
      apiFetch("/v1/me/sessions"),
      apiFetch("/v1/me/sessions"),
    ]);
    expect(fetchMock).toHaveBeenCalledTimes(1);
    expect(a).toEqual({ items: [] });
    expect(b).not.toBe(a);
  });

  it("asks again for a read made after the first has answered", async () => {
    const fetchMock = serve();
    await apiFetch("/v1/me/sessions");
    await apiFetch("/v1/me/sessions");
    expect(fetchMock).toHaveBeenCalledTimes(2);
  });

  it("asks again for a read made after a write started", async () => {
    const fetchMock = serve();
    const first = apiFetch("/v1/me/sessions");
    const write = apiFetch("/v1/me/sessions", { method: "POST", json: {} });
    const second = apiFetch("/v1/me/sessions");
    await Promise.all([first, write, second]);
    expect(fetchMock).toHaveBeenCalledTimes(3);
  });
});

describe("apiFetch Retry-After", () => {
  it("keeps the seconds a refusal asks for", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(
        async () =>
          new Response(
            JSON.stringify({
              error: { code: "rate_limited", message: "Wait" },
            }),
            { status: 429, headers: { "Retry-After": "3600" } },
          ),
      ),
    );
    const failure = await apiFetch("/v1/auth/email/code", {
      method: "POST",
      json: {},
    }).catch((e: unknown) => e);
    expect(failure).toBeInstanceOf(ApiError);
    expect((failure as ApiError).retryAfter).toBe(3600);
  });
});
