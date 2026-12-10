// A request that carried a session and was answered token_expired or
// unauthenticated is announced on window, so the shell can end the session.
import { afterEach, describe, expect, it, vi } from "vitest";
import { ApiError, apiFetch, SESSION_EXPIRED } from "./api";

function reply(status: number, code: string) {
  return new Response(JSON.stringify({ error: { code, message: "no" } }), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

afterEach(() => vi.unstubAllGlobals());

async function heardFor(
  status: number,
  code: string,
  headers?: Record<string, string>,
) {
  vi.stubGlobal("fetch", vi.fn().mockResolvedValue(reply(status, code)));
  const heard = vi.fn();
  window.addEventListener(SESSION_EXPIRED, heard);
  await expect(apiFetch("/v1/me", { headers })).rejects.toBeInstanceOf(
    ApiError,
  );
  window.removeEventListener(SESSION_EXPIRED, heard);
  return heard.mock.calls.length;
}

describe("apiFetch and an ended session", () => {
  it.each(["token_expired", "unauthenticated"])(
    "announces a 401 %s and still throws",
    async (code) => {
      expect(await heardFor(401, code)).toBe(1);
    },
  );

  it.each([
    [401, "code_invalid"],
    [401, "handoff_invalid"],
    [403, "forbidden"],
    [403, "unauthenticated"],
    [404, "not_found"],
    [429, "rate_limited"],
  ])("does not announce a %s %s", async (status, code) => {
    expect(await heardFor(status, code)).toBe(0);
  });

  it("does not announce a refused upload ticket", async () => {
    expect(
      await heardFor(401, "unauthenticated", { "Upload-Ticket": "t" }),
    ).toBe(0);
  });
});
