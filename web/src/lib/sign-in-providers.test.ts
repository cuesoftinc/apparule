// @vitest-environment node

import { describe, expect, it, vi } from "vitest";
import { signInProviders } from "./sign-in-providers";

const API = "http://common.test";

const answering = (body: unknown, status = 200) =>
  vi.fn<typeof fetch>(async () => Response.json(body, { status }));

describe("signInProviders", () => {
  it("shows Apple when the API reports it configured", async () => {
    const fetchImpl = answering({ google: true, apple: true, email: true });
    expect(
      await signInProviders({ testMode: false, apiUrl: API, fetchImpl }),
    ).toEqual({ google: true, apple: true, email: true, phone: false });
    expect(fetchImpl.mock.calls[0][0]).toBe(`${API}/api/v1/auth/providers`);
  });

  it("keeps the origin the callbacks land on, and drops anything that is not a web address", async () => {
    const named = answering({
      google: true,
      callback_origin: "https://apparule.cuesoft.io",
    });
    expect(
      (
        await signInProviders({
          testMode: false,
          apiUrl: API,
          fetchImpl: named,
        })
      ).callbackOrigin,
    ).toBe("https://apparule.cuesoft.io");
    const odd = answering({ google: true, callback_origin: "javascript:x" });
    expect(
      await signInProviders({ testMode: false, apiUrl: API, fetchImpl: odd }),
    ).not.toHaveProperty("callbackOrigin");
  });

  it("hides Apple when the API reports it off", async () => {
    const fetchImpl = answering({ google: true, apple: false, email: true });
    expect(
      (await signInProviders({ testMode: false, apiUrl: API, fetchImpl }))
        .apple,
    ).toBe(false);
  });

  it("hides Apple unless the answer is exactly true", async () => {
    for (const apple of ["true", 1, null, undefined]) {
      const fetchImpl = answering({ google: true, apple, email: true });
      expect(
        (await signInProviders({ testMode: false, apiUrl: API, fetchImpl }))
          .apple,
      ).toBe(false);
    }
  });

  it("hides Apple when the API errors, is unreachable, times out or is not JSON", async () => {
    const cases: Array<typeof fetch> = [
      answering({ error: { code: "x" } }, 503),
      answering({ error: { code: "not_found" } }, 404),
      answering({ google: true, apple: true, email: true }, 503),
      vi.fn<typeof fetch>(async () => {
        throw new TypeError("fetch failed");
      }),
      vi.fn<typeof fetch>(async () => new Response("<html>", { status: 200 })),
      vi.fn<typeof fetch>(
        (_url, init) =>
          new Promise((_resolve, reject) => {
            init?.signal?.addEventListener("abort", () =>
              reject(new DOMException("timeout", "TimeoutError")),
            );
          }),
      ),
    ];
    for (const fetchImpl of cases) {
      expect(
        await signInProviders({
          testMode: false,
          apiUrl: API,
          fetchImpl,
          timeoutMs: 20,
        }),
      ).toEqual({ google: true, apple: false, email: true, phone: false });
    }
  });

  it("hides Apple without an API address and never calls out", async () => {
    const fetchImpl = answering({ apple: true });
    expect(
      (
        await signInProviders({
          testMode: false,
          apiUrl: null,
          fetchImpl,
        })
      ).apple,
    ).toBe(false);
    expect(fetchImpl).not.toHaveBeenCalled();
  });

  it("shows every method in TEST_MODE without calling the API", async () => {
    const fetchImpl = answering({ apple: false });
    expect(
      await signInProviders({ testMode: true, apiUrl: API, fetchImpl }),
    ).toEqual({ google: true, apple: true, email: true, phone: true });
    expect(fetchImpl).not.toHaveBeenCalled();
  });
});
