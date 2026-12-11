import { afterEach, describe, expect, it, vi } from "vitest";
import sitemap from "./sitemap";

afterEach(() => vi.unstubAllEnvs());

describe("sitemap.xml", () => {
  it("lists the home page, the API reference, support, account deletion and child safety on the open-source host", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    expect(sitemap().map(({ url }) => url)).toEqual([
      "https://apparule.cuesoft.io",
      "https://apparule.cuesoft.io/docs/api",
      "https://apparule.cuesoft.io/support",
      "https://apparule.cuesoft.io/delete-account",
      "https://apparule.cuesoft.io/privacy",
      "https://apparule.cuesoft.io/child-safety",
    ]);
  });

  it("lists the same routes on the commercial host, never the open-source one", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "");
    const urls = sitemap().map(({ url }) => url);
    expect(urls).toEqual([
      "https://apparule.com",
      "https://apparule.com/docs/api",
      "https://apparule.com/support",
      "https://apparule.com/delete-account",
      "https://apparule.com/privacy",
      "https://apparule.com/child-safety",
    ]);
    expect(urls.join()).not.toContain("cuesoft.io");
  });

  it("keeps the app shell and sign-in out and dates no entry", () => {
    vi.stubEnv("NEXT_PUBLIC_EDITION", "open-source");
    for (const entry of sitemap()) {
      expect(new URL(entry.url).pathname).not.toMatch(
        /^\/(dashboard|signin|api)(\/|$)/,
      );
      expect(entry.lastModified).toBeUndefined();
    }
  });

  it("follows NEXT_PUBLIC_SITE_URL", () => {
    vi.stubEnv("NEXT_PUBLIC_SITE_URL", "https://atelier.example");
    expect(sitemap()[0].url).toBe("https://atelier.example");
  });
});
