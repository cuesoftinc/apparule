// @vitest-environment node

import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { profilePreviewRepo } from "./profile-preview-repo";

const headers = (values: Record<string, string> = {}) => ({
  get: (name: string) => values[name.toLowerCase()] ?? null,
});

describe("profilePreviewRepo (the /u/{username} link preview read)", () => {
  const calls: Array<{ url: string; init: RequestInit }> = [];
  let answer: () => Response;

  beforeEach(() => {
    process.env.API_URL = "http://common:8080";
    vi.stubGlobal(
      "fetch",
      vi.fn(async (url: string, init: RequestInit) => {
        calls.push({ url, init });
        return answer();
      }),
    );
  });

  afterEach(() => {
    vi.unstubAllGlobals();
    delete process.env.API_URL;
    calls.length = 0;
  });

  it("reads a designer with no session and keeps only the preview fields", async () => {
    answer = () =>
      Response.json({
        kind: "designer",
        designer: {
          username: "zainab",
          display_name: "Atelier Zainab",
          avatar_url: "https://cdn.example/z.jpg",
          bio: " Aso oke ",
          payout_account: { account_last4: "1234" },
        },
      });
    const preview = await profilePreviewRepo.get(
      "Zainab",
      headers({ cookie: "session=must-not-travel" }),
    );
    expect(calls[0].url).toBe("http://common:8080/api/v1/profiles/zainab");
    expect(
      Object.keys((calls[0].init.headers ?? {}) as Record<string, string>),
    ).not.toContain("cookie");
    expect(preview).toEqual({
      username: "zainab",
      displayName: "Atelier Zainab",
      avatarUrl: "https://cdn.example/z.jpg",
      bio: "Aso oke",
    });
  });

  it("reads a shopper's account", async () => {
    answer = () =>
      Response.json({
        kind: "user",
        account: {
          username: "ibukun.o.dairo",
          display_name: "Ibukun Dairo",
          avatar_url: null,
        },
      });
    expect(await profilePreviewRepo.get("ibukun.o.dairo", headers())).toEqual({
      username: "ibukun.o.dairo",
      displayName: "Ibukun Dairo",
      avatarUrl: null,
      bio: "",
    });
  });

  it("is null for a profile hidden from a visitor, and asks nothing for a reserved name", async () => {
    answer = () => new Response("{}", { status: 404 });
    expect(await profilePreviewRepo.get("gone.away", headers())).toBeNull();
    expect(await profilePreviewRepo.get("settings", headers())).toBeNull();
    expect(calls).toHaveLength(1);
  });
});
