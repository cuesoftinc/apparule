// The approval token never rides in a URL: the page posts it in the body, so
// no request log (the web host's, the load balancer's or the API's) holds it.
import { afterEach, describe, expect, it, vi } from "vitest";
import { accountRepo } from "./account-repo";

afterEach(() => vi.unstubAllGlobals());

const TOKEN = "pc-secret-token-that-approves-a-child";

describe("the parent's link calls", () => {
  it.each([
    ["open", () => accountRepo.parentConsentLink(TOKEN), {}],
    [
      "decision",
      () => accountRepo.decideParentConsent(TOKEN, "withdraw"),
      { decision: "withdraw" },
    ],
  ] as const)(
    "%s sends the token in the body only",
    async (route, call, extra) => {
      const fetch = vi.fn().mockResolvedValue(
        new Response(JSON.stringify({ state: "approved" }), {
          status: 200,
          headers: { "Content-Type": "application/json" },
        }),
      );
      vi.stubGlobal("fetch", fetch);
      await call();
      expect(fetch).toHaveBeenCalledTimes(1);
      const [url, init] = fetch.mock.calls[0] as [string, RequestInit];
      expect(String(url)).not.toContain(TOKEN);
      expect(String(url)).toMatch(new RegExp(`/v1/parent-consent/${route}$`));
      expect(init.method).toBe("POST");
      expect(JSON.parse(String(init.body))).toEqual({ token: TOKEN, ...extra });
    },
  );
});
