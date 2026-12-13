// A failed call is reported with the X-Request-Id the API logged it under
// (system-design.md §9.3): every request carries one, a failure reads the
// echoed id (else the sent one), only a server error or a call with no answer
// is reported, and an error that reaches Datadog RUM carries it as dd_context.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";

const error = vi.hoisted(() => vi.fn());
const config = vi.hoisted(() => ({ testMode: false }));

vi.mock("@/lib/browser-log", () => ({ browserLog: { error } }));
vi.mock("@/config/env", () => ({
  env: {
    get testMode() {
      return config.testMode;
    },
  },
}));

import { setActiveLocale } from "@/i18n/active";
import { ApiError, apiFetch } from "./api";

const lastSentId = (fetchMock: ReturnType<typeof vi.fn>) =>
  (fetchMock.mock.calls.at(-1)?.[1] as RequestInit).headers as Record<
    string,
    string
  >;

beforeEach(() => {
  config.testMode = false;
  error.mockClear();
});
afterEach(() => vi.unstubAllGlobals());

const answer = (status: number, body: unknown, headers: HeadersInit = {}) => {
  const fetchMock = vi.fn(
    async () => new Response(JSON.stringify(body), { status, headers }),
  );
  vi.stubGlobal("fetch", fetchMock);
  return fetchMock;
};

describe("Accept-Language on API calls", () => {
  it("names the language the page is in, so a sign-in carries it", async () => {
    const fetchMock = answer(200, {});
    setActiveLocale("ar");
    try {
      await apiFetch("/v1/feed");
      expect(lastSentId(fetchMock)["accept-language"]).toBe("ar");
      setActiveLocale("en");
      await apiFetch("/v1/feed");
      expect(lastSentId(fetchMock)["accept-language"]).toBe("en");
    } finally {
      setActiveLocale("en");
    }
  });
});

describe("X-Request-Id on API calls", () => {
  it("every call sends one the API will keep", async () => {
    const fetchMock = answer(200, {});
    await apiFetch("/v1/feed");
    const id = lastSentId(fetchMock)["x-request-id"];
    expect(id).toMatch(/^[0-9a-f-]+$/i);
    expect(id.length).toBeLessThanOrEqual(64);
    await apiFetch("/v1/feed");
    expect(lastSentId(fetchMock)["x-request-id"]).not.toBe(id);
  });

  it("a failure carries the id the API answered with", async () => {
    answer(
      500,
      { error: { code: "internal", message: "boom" } },
      { "x-request-id": "server-id-1" },
    );
    const failure = (await apiFetch("/v1/feed").catch(
      (e: unknown) => e,
    )) as ApiError;
    expect(failure.requestId).toBe("server-id-1");
    expect(
      (failure as unknown as { dd_context: Record<string, unknown> })
        .dd_context,
    ).toEqual({ request_id: "server-id-1", status: 500, code: "internal" });
  });

  it("a failure whose answer carries no id keeps the one it sent", async () => {
    const fetchMock = answer(502, { error: { code: "backend_unavailable" } });
    const failure = (await apiFetch("/v1/feed").catch(
      (e: unknown) => e,
    )) as ApiError;
    expect(failure.requestId).toBe(lastSentId(fetchMock)["x-request-id"]);
  });

  it("an id the API would drop is not trusted", async () => {
    const fetchMock = answer(
      500,
      { error: { code: "internal" } },
      { "x-request-id": "x".repeat(65) },
    );
    const failure = (await apiFetch("/v1/feed").catch(
      (e: unknown) => e,
    )) as ApiError;
    expect(failure.requestId).toBe(lastSentId(fetchMock)["x-request-id"]);
  });
});

describe("failed calls reported to Datadog logs", () => {
  it("a server error is reported with its id, route without the query, status and code", async () => {
    answer(
      503,
      { error: { code: "session_unavailable", message: "later" } },
      { "x-request-id": "abc" },
    );
    await apiFetch("/v1/feed?cursor=secret", { method: "POST" }).catch(
      () => {},
    );
    expect(error).toHaveBeenCalledTimes(1);
    expect(error).toHaveBeenCalledWith("api.call_failed", {
      attributes: {
        request_id: "abc",
        method: "POST",
        route: "/v1/feed",
        status: 503,
        code: "session_unavailable",
      },
    });
  });

  it("an answer that is not an error envelope is reported as unknown_error", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => new Response("<html>", { status: 500 })),
    );
    await apiFetch("/v1/feed").catch(() => {});
    expect(error.mock.calls[0][1].attributes).toMatchObject({
      status: 500,
      code: "unknown_error",
    });
  });

  it("a call that got no answer is reported with the id it sent", async () => {
    const fetchMock = vi.fn(async () => {
      throw new TypeError("Failed to fetch");
    });
    vi.stubGlobal("fetch", fetchMock);
    await expect(apiFetch("/v1/feed")).rejects.toThrow("Failed to fetch");
    expect(error.mock.calls[0][1].attributes).toEqual({
      request_id: lastSentId(fetchMock)["x-request-id"],
      method: "GET",
      route: "/v1/feed",
      status: 0,
      code: "network_error",
    });
  });

  it("an aborted call is not a failure", async () => {
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => {
        throw new DOMException("Aborted", "AbortError");
      }),
    );
    await apiFetch("/v1/feed").catch(() => {});
    expect(error).not.toHaveBeenCalled();
  });

  it("a refusal (4xx) stays with the screen that asked", async () => {
    for (const status of [401, 403, 404, 409, 422, 429]) {
      answer(status, { error: { code: "refused", message: "no" } });
      await apiFetch("/v1/feed").catch(() => {});
    }
    expect(error).not.toHaveBeenCalled();
  });

  it("nothing is reported in TEST_MODE", async () => {
    config.testMode = true;
    answer(500, { error: { code: "internal", message: "boom" } });
    await apiFetch("/v1/feed").catch(() => {});
    vi.stubGlobal(
      "fetch",
      vi.fn(async () => {
        throw new TypeError("Failed to fetch");
      }),
    );
    await apiFetch("/v1/feed").catch(() => {});
    expect(error).not.toHaveBeenCalled();
  });
});
